#import "TouchPosition.h"

BOOL TouchGetPosition(NSTouch *touch, NSPoint *position) {
    @try {
        *position = touch.normalizedPosition;
        return YES;
    } @catch (NSException *exception) {
        return NO;
    }
}
