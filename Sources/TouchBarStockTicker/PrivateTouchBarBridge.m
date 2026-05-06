#import "PrivateTouchBarBridge.h"
#import <dlfcn.h>

typedef void (*ControlStripPresenceFunction)(NSTouchBarItemIdentifier identifier, BOOL present);
typedef void (*SystemModalCloseBoxFunction)(BOOL show);

static ControlStripPresenceFunction controlStripPresenceFunction = NULL;
static SystemModalCloseBoxFunction systemModalCloseBoxFunction = NULL;

@interface NSTouchBarItem (StockTickerPrivate)
+ (void)addSystemTrayItem:(NSTouchBarItem *)item;
+ (void)removeSystemTrayItem:(NSTouchBarItem *)item;
@end

@interface NSTouchBar (StockTickerPrivate)
+ (void)presentSystemModalTouchBar:(NSTouchBar *)touchBar systemTrayItemIdentifier:(NSTouchBarItemIdentifier)identifier;
+ (void)presentSystemModalFunctionBar:(NSTouchBar *)touchBar systemTrayItemIdentifier:(NSTouchBarItemIdentifier)identifier;
+ (void)dismissSystemModalTouchBar:(NSTouchBar *)touchBar;
+ (void)dismissSystemModalFunctionBar:(NSTouchBar *)touchBar;
@end

__attribute__((constructor)) static void loadDFRFoundation(void) {
    void *handle = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY);
    if (handle == NULL) {
        return;
    }

    controlStripPresenceFunction = (ControlStripPresenceFunction)dlsym(handle, "DFRElementSetControlStripPresenceForIdentifier");
    systemModalCloseBoxFunction = (SystemModalCloseBoxFunction)dlsym(handle, "DFRSystemModalShowsCloseBoxWhenFrontMost");
}

@implementation NSTouchBarItem (StockTickerControlStrip)

- (void)stockTicker_addToSystemTray {
    if ([NSTouchBarItem respondsToSelector:@selector(addSystemTrayItem:)]) {
        [NSTouchBarItem addSystemTrayItem:self];
    }
}

- (void)stockTicker_removeFromSystemTray {
    if ([NSTouchBarItem respondsToSelector:@selector(removeSystemTrayItem:)]) {
        [NSTouchBarItem removeSystemTrayItem:self];
    }
}

- (void)stockTicker_setControlStripPresence:(BOOL)present {
    if (controlStripPresenceFunction != NULL) {
        controlStripPresenceFunction(self.identifier, present);
    }
}

@end

@implementation NSTouchBar (StockTickerSystemModal)

- (void)stockTicker_presentAsSystemModalForItem:(NSTouchBarItem *)item {
    if (@available(macOS 10.14, *)) {
        if ([NSTouchBar respondsToSelector:@selector(presentSystemModalTouchBar:systemTrayItemIdentifier:)]) {
            [NSTouchBar presentSystemModalTouchBar:self systemTrayItemIdentifier:item.identifier];
        }
    } else {
        if ([NSTouchBar respondsToSelector:@selector(presentSystemModalFunctionBar:systemTrayItemIdentifier:)]) {
            [NSTouchBar presentSystemModalFunctionBar:self systemTrayItemIdentifier:item.identifier];
        }
    }
}

- (void)stockTicker_dismissSystemModal {
    if (@available(macOS 10.14, *)) {
        if ([NSTouchBar respondsToSelector:@selector(dismissSystemModalTouchBar:)]) {
            [NSTouchBar dismissSystemModalTouchBar:self];
        }
    } else {
        if ([NSTouchBar respondsToSelector:@selector(dismissSystemModalFunctionBar:)]) {
            [NSTouchBar dismissSystemModalFunctionBar:self];
        }
    }
}

+ (void)stockTicker_setSystemModalShowsCloseBoxWhenFrontMost:(BOOL)show {
    if (systemModalCloseBoxFunction != NULL) {
        systemModalCloseBoxFunction(show);
    }
}

@end
