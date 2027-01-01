#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Preserve the Objective-C block boundary. A Swift-only double can hide
// the executor check Swift inserts for the legacy launch callback.
static inline void legacyRegister(dispatch_queue_t _Nullable queue, id request, void (^handler)(id)) {
    dispatch_queue_t delivery = queue ?: dispatch_queue_create("fixture.background", DISPATCH_QUEUE_SERIAL);
    dispatch_async(delivery, ^{
        if (!queue && [NSThread isMainThread]) { _exit(3); }
        handler(request);
    });
}
NS_ASSUME_NONNULL_END
