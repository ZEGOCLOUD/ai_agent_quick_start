#import "ZegoVideoCallAgent.h"
#import "ZegoAIServiceCommonResponse.h"

@interface ZegoVideoCallAgent ()

@property (nonatomic, readwrite, getter=isCancelled) BOOL cancelled;
@property (nonatomic, copy, nullable) NSString *instanceId;
@property (nonatomic, readwrite, copy, nullable) NSString *agentUserId;
@property (nonatomic, copy) void (^stop)(NSString *);
@property (nonatomic) BOOL publishing;
@property (nonatomic) BOOL firstVideoFrameSent;

@end

@implementation ZegoVideoCallAgent

- (instancetype)initWithStop:(void (^)(NSString *))stop {
    self = [super init];
    if (self) {
        _stop = [stop copy];
    }
    return self;
}

static NSString *ValidID(id value) {
    if (![value isKindOfClass:NSString.class]) {
        return nil;
    }
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length ? value : nil;
}

- (NSString *)receiveStart:(ZegoAIServiceCommonResponse *)response error:(NSError **)error {
    if (!response.isSuccess) {
        if (!self.isCancelled && error) {
            *error = [NSError errorWithDomain:@"ZegoVideoCall" code:response.code userInfo:@{
                NSLocalizedDescriptionKey: response.message ?: @"启动视频通话失败"
            }];
        }
        return nil;
    }

    NSDictionary *data = [response.data isKindOfClass:NSDictionary.class] ? response.data : nil;
    NSString *instanceId = ValidID(data[@"agent_instance_id"]);
    if (self.isCancelled) {
        // 关闭页面后，仍要释放请求刚创建的实例。
        if (instanceId) {
            self.stop(instanceId);
        }
        return nil;
    }

    self.instanceId = instanceId;
    NSString *streamId = ValidID(data[@"agent_stream_id"]);
    if (!instanceId || !streamId) {
        [self cancel];
        if (error) {
            *error = [NSError errorWithDomain:@"ZegoVideoCall" code:-1 userInfo:@{
                NSLocalizedDescriptionKey: @"视频通话响应缺少有效的实例或流 ID"
            }];
        }
        return nil;
    }

    self.agentUserId = ValidID(data[@"agent_user_id"]);
    return streamId;
}

- (BOOL)markPublishing {
    self.publishing = YES;
    return self.firstVideoFrameSent;
}

- (BOOL)markFirstVideoFrame {
    self.firstVideoFrameSent = YES;
    return self.publishing;
}

- (void)cancel {
    if (self.isCancelled) {
        return;
    }
    self.cancelled = YES;
    NSString *instanceId = self.instanceId;
    self.instanceId = nil;
    if (instanceId) {
        self.stop(instanceId);
    }
}

@end
