#import <AppKit/AppKit.h>

/// Where a finger is on the trackpad, from 0 to 1 on both axes. AppKit raises an exception
/// for some fingers that Universal Control forwards from another Mac, and Swift can't catch it.
BOOL TouchGetPosition(NSTouch *_Nonnull touch, NSPoint *_Nonnull position);
