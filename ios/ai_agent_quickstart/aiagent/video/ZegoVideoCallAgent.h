#import <Foundation/Foundation.h>

@class ZegoAIServiceCommonResponse;

NS_ASSUME_NONNULL_BEGIN

@interface ZegoVideoCallAgent : NSObject

@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
@property (nonatomic, readonly, copy, nullable) NSString *agentUserId;

- (instancetype)initWithStop:(void (^)(NSString *instanceId))stop;
- (BOOL)markPublishing;
- (BOOL)markFirstVideoFrame;
- (nullable NSString *)receiveStart:(ZegoAIServiceCommonResponse *)response
                             error:(NSError * _Nullable * _Nullable)error;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
