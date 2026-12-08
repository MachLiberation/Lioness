#pragma once
#import <Foundation/Foundation.h>
NSDictionary *LionessPresentLocalMenu(NSDictionary *request);

NSDictionary *LionessPresentLocalMenuWithSubmenus(NSDictionary *request, NSDictionary * (^provider)(NSNumber *submenuId));
