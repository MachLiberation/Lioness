// Decompresses a bzip2 file to stdout on every core. bzip2 blocks are independent: each is found by its 48-bit magic,
// rewrapped as a one-block stream (whose stream CRC is then just the block's CRC) and handed to libbz2, which checks it.
// Output keeps the file's order. Anything unexpected exits nonzero, so that the caller can fall back to plain bzip2.
// LionessSetup.sh uses it for Essentials.pkg's 2.6 GB Payload, which /usr/bin/bzip2 takes a minute and a half over.
//   LionessBunzip2 file.bz2 | tar -xqf - ...
#include <bzlib.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

static const uint64_t kBlockMagic = 0x314159265359ULL, kEndMagic = 0x177245385090ULL;
enum { kMagicBits = 48, kScanThreads = 16, kMaxThreads = 32 };

static const uint8_t *in;
static size_t inLength;
static char level = '9';

typedef struct { uint64_t *at; size_t count, capacity; } Marks;   // bit offsets, ascending
static void Add(Marks *m, uint64_t at) {
    if (m->count == m->capacity) {
        m->capacity = m->capacity ? m->capacity * 2 : 1024;
        m->at = realloc(m->at, m->capacity * sizeof *m->at);
        if (!m->at) exit(1);
    }
    m->at[m->count++] = at;
}

// For each magic and each bit shift, the byte after the one the magic starts in: a cheap first test before the full one.
static uint8_t shiftsFor[2][256];
static uint8_t ByteOf(uint64_t magic, int first) {   // magic bits first..first+7, from the top
    return (uint8_t)(magic >> (kMagicBits - 8 - first));
}
static void BuildFilter(void) {
    for (int s = 0; s < 8; s++) {
        shiftsFor[0][ByteOf(kBlockMagic, 8 - s)] |= 1 << s;
        shiftsFor[1][ByteOf(kEndMagic, 8 - s)] |= 1 << s;
    }
}
static uint64_t Be64(const uint8_t *p) {
    uint64_t v = 0;
    for (int i = 0; i < 8; i++) v = v << 8 | p[i];
    return v;
}

typedef struct { size_t from, to; Marks blocks, ends; } Scan;
static void *ScanRange(void *arg) {
    Scan *scan = arg;
    for (size_t p = scan->from; p < scan->to && p + 8 <= inLength; p++) {
        uint8_t b = in[p + 1];
        if (!(shiftsFor[0][b] | shiftsFor[1][b])) continue;
        uint64_t w = Be64(in + p);
        for (int s = 0; s < 8; s++) {
            uint64_t v = (w >> (16 - s)) & 0xFFFFFFFFFFFFULL;
            if (v == kBlockMagic) Add(&scan->blocks, (uint64_t)p * 8 + s);
            else if (v == kEndMagic) Add(&scan->ends, (uint64_t)p * 8 + s);
        }
    }
    return NULL;
}

typedef struct { uint64_t from, to; char *data; size_t length; int ready; } Block;
static Block *blocks;
static size_t blockCount, nextToTake, nextToWrite, window;
static int failed;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;

static uint32_t ReadBits(uint64_t at, int n) {
    uint32_t v = 0;
    for (int i = 0; i < n; i++, at++) v = v << 1 | ((in[at >> 3] >> (7 - (at & 7))) & 1);
    return v;
}
static void PutBits(uint8_t *out, uint64_t at, uint64_t value, int n) {
    for (int i = n - 1; i >= 0; i--, at++)
        if ((value >> i) & 1) out[at >> 3] |= (uint8_t)(0x80 >> (at & 7));
}

// One block as a stream of its own: header, the block's bits, end magic, and the block CRC as the stream CRC.
static int Inflate(Block *block) {
    uint64_t bits = block->to - block->from;
    size_t streamLength = 4 + (size_t)((bits + kMagicBits + 32 + 7) / 8) + 1;
    uint8_t *stream = calloc(1, streamLength);
    if (!stream) return 0;
    memcpy(stream, "BZh", 3);
    stream[3] = (uint8_t)level;
    size_t first = (size_t)(block->from >> 3), bytes = (size_t)((bits + 7) / 8);
    int shift = (int)(block->from & 7);
    for (size_t i = 0; i < bytes; i++) {
        uint8_t hi = in[first + i], lo = first + i + 1 < inLength ? in[first + i + 1] : 0;
        stream[4 + i] = shift ? (uint8_t)(hi << shift | lo >> (8 - shift)) : hi;
    }
    if (bits % 8) stream[4 + bytes - 1] &= (uint8_t)(0xFF << (8 - bits % 8));
    uint64_t at = 32 + bits;
    PutBits(stream, at, kEndMagic, kMagicBits);
    PutBits(stream, at + kMagicBits, ReadBits(block->from + kMagicBits, 32), 32);

    bz_stream z = { 0 };
    int ok = BZ2_bzDecompressInit(&z, 0, 0) == BZ_OK;
    size_t capacity = 1 << 20, length = 0;
    char *out = malloc(capacity);
    z.next_in = (char *)stream;
    z.avail_in = (unsigned)streamLength;
    while (ok && out) {
        if (length == capacity) {
            char *bigger = realloc(out, capacity *= 2);
            if (!bigger) { ok = 0; break; }
            out = bigger;
        }
        z.next_out = out + length;
        z.avail_out = (unsigned)(capacity - length);
        int r = BZ2_bzDecompress(&z);
        length = capacity - z.avail_out;
        if (r == BZ_STREAM_END) break;
        if (r != BZ_OK || (z.avail_in == 0 && z.avail_out != 0)) ok = 0;
    }
    BZ2_bzDecompressEnd(&z);
    free(stream);
    if (!ok || !out) { free(out); return 0; }
    block->data = out;
    block->length = length;
    return 1;
}

static void *Work(void *unused) {
    (void)unused;
    for (;;) {
        pthread_mutex_lock(&lock);
        while (!failed && nextToTake < blockCount && nextToTake >= nextToWrite + window) pthread_cond_wait(&changed, &lock);
        if (failed || nextToTake >= blockCount) { pthread_mutex_unlock(&lock); return NULL; }
        Block *block = &blocks[nextToTake++];
        pthread_mutex_unlock(&lock);
        int ok = Inflate(block);
        pthread_mutex_lock(&lock);
        if (ok) block->ready = 1; else failed = 1;
        pthread_cond_broadcast(&changed);
        pthread_mutex_unlock(&lock);
    }
}

int main(int argc, char **argv) {
    if (argc != 2) { fprintf(stderr, "usage: %s file.bz2 > out\n", argv[0]); return 2; }
    signal(SIGPIPE, SIG_IGN);   // the reader may stop early (tar -q); that is a write error, handled below
    int fd = open(argv[1], O_RDONLY);
    struct stat st;
    if (fd < 0 || fstat(fd, &st) != 0 || st.st_size < 14) { perror(argv[1]); return 1; }
    inLength = (size_t)st.st_size;
    in = mmap(NULL, inLength, PROT_READ, MAP_PRIVATE, fd, 0);
    if (in == MAP_FAILED || memcmp(in, "BZh", 3) != 0 || in[3] < '1' || in[3] > '9') { fprintf(stderr, "not bzip2\n"); return 1; }
    level = (char)in[3];
    madvise((void *)in, inLength, MADV_SEQUENTIAL);

    BuildFilter();
    Scan scans[kScanThreads];
    pthread_t threads[kMaxThreads];
    size_t step = inLength / kScanThreads + 1;
    for (int i = 0; i < kScanThreads; i++) {
        scans[i] = (Scan){ .from = i * step, .to = (i + 1) * step };
        pthread_create(&threads[i], NULL, ScanRange, &scans[i]);
    }
    Marks starts = { 0 }, ends = { 0 };
    for (int i = 0; i < kScanThreads; i++) {
        pthread_join(threads[i], NULL);
        for (size_t j = 0; j < scans[i].blocks.count; j++) Add(&starts, scans[i].blocks.at[j]);
        for (size_t j = 0; j < scans[i].ends.count; j++) Add(&ends, scans[i].ends.at[j]);
    }
    if (!starts.count || !ends.count) { fprintf(stderr, "no bzip2 blocks\n"); return 1; }

    // Each block runs to the next block or the end of its stream, whichever comes first.
    blocks = calloc(starts.count, sizeof *blocks);
    size_t e = 0;
    for (size_t i = 0; i < starts.count; i++) {
        uint64_t to = i + 1 < starts.count ? starts.at[i + 1] : UINT64_MAX;
        while (e < ends.count && ends.at[e] <= starts.at[i]) e++;
        if (e < ends.count && ends.at[e] < to) to = ends.at[e];
        if (to == UINT64_MAX) { fprintf(stderr, "no end to the last block\n"); return 1; }
        blocks[blockCount++] = (Block){ .from = starts.at[i], .to = to };
    }

    long cores = sysconf(_SC_NPROCESSORS_ONLN);
    int workers = cores < 1 ? 1 : cores > kMaxThreads ? kMaxThreads : (int)cores;
    window = (size_t)workers * 4;
    for (int i = 0; i < workers; i++) pthread_create(&threads[i], NULL, Work, NULL);

    int status = 0;
    for (size_t k = 0; k < blockCount; k++) {
        pthread_mutex_lock(&lock);
        while (!blocks[k].ready && !failed) pthread_cond_wait(&changed, &lock);
        int ok = blocks[k].ready;
        pthread_mutex_unlock(&lock);
        if (!ok) { fprintf(stderr, "block %zu did not decompress\n", k); status = 1; break; }
        for (size_t done = 0; done < blocks[k].length;) {
            ssize_t n = write(STDOUT_FILENO, blocks[k].data + done, blocks[k].length - done);
            if (n <= 0) { status = 3; break; }   // the reader has what it wanted, or is gone
            done += (size_t)n;
        }
        free(blocks[k].data);
        blocks[k].data = NULL;
        pthread_mutex_lock(&lock);
        nextToWrite = k + 1;
        if (status) failed = 1;
        pthread_cond_broadcast(&changed);
        pthread_mutex_unlock(&lock);
        if (status) break;
    }
    for (int i = 0; i < workers; i++) pthread_join(threads[i], NULL);
    return status;
}
