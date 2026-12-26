#import <UIKit/UIKit.h>

// The proxy declares a nonnull NSUUID. During host detachment UIKit can still
// return nil. Bridge the public getter as optional before Swift constructs UUID.
static inline NSUUID * _Nullable TKDocumentIdentifier(id<UITextDocumentProxy> _Nullable proxy) {
    return proxy.documentIdentifier;
}
