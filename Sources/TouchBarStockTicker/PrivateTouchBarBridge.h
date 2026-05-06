#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSTouchBarItem (StockTickerControlStrip)
- (void)stockTicker_addToSystemTray;
- (void)stockTicker_removeFromSystemTray;
- (void)stockTicker_setControlStripPresence:(BOOL)present;
@end

@interface NSTouchBar (StockTickerSystemModal)
- (void)stockTicker_presentAsSystemModalForItem:(NSTouchBarItem *)item;
- (void)stockTicker_dismissSystemModal;
+ (void)stockTicker_setSystemModalShowsCloseBoxWhenFrontMost:(BOOL)show;
@end

NS_ASSUME_NONNULL_END
