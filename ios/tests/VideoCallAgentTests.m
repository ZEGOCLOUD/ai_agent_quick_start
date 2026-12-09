#import <Foundation/Foundation.h>
#import "ZegoVideoCallAgent.h"
#import "ZegoAIServiceCommonResponse.h"

static ZegoAIServiceCommonResponse *Response(NSInteger code, NSDictionary *data) {
    ZegoAIServiceCommonResponse *response = [ZegoAIServiceCommonResponse new];
    response.code = code;
    response.message = @"Agent rejected";
    response.data = data;
    return response;
}

int main(void) {
    @autoreleasepool {
        NSMutableArray<NSString *> *stopped = [NSMutableArray array];
        void (^stop)(NSString *) = ^(NSString *instanceId) { [stopped addObject:instanceId]; };
        NSDictionary *data = @{@"agent_instance_id": @"instance", @"agent_stream_id": @"agent-stream"};

        ZegoVideoCallAgent *publishingFirst = [[ZegoVideoCallAgent alloc] initWithStop:stop];
        NSCAssert(![publishingFirst markPublishing] && [publishingFirst markFirstVideoFrame],
                  @"必须等到发布成功和首帧发送");
        ZegoVideoCallAgent *frameFirst = [[ZegoVideoCallAgent alloc] initWithStop:stop];
        NSCAssert(![frameFirst markFirstVideoFrame] && [frameFirst markPublishing],
                  @"允许首帧回调先于发布状态");

        NSData *failure = [@"{\"code\":8123,\"message\":\"创建实例失败\"}" dataUsingEncoding:NSUTF8StringEncoding];
        ZegoAIServiceCommonResponse *rejected = [ZegoAIServiceCommonResponse responseWithHTTPStatus:500 data:failure];
        NSCAssert(rejected.code == 8123 && [rejected.message isEqualToString:@"创建实例失败"],
                  @"HTTP 失败也应保留后台业务错误");
        NSData *success = [@"{\"code\":0}" dataUsingEncoding:NSUTF8StringEncoding];
        NSCAssert([ZegoAIServiceCommonResponse responseWithHTTPStatus:500 data:success].code == 500,
                  @"HTTP 失败不能被业务码零覆盖");

        NSError *error = nil;
        ZegoVideoCallAgent *failed = [[ZegoVideoCallAgent alloc] initWithStop:stop];
        NSCAssert([failed receiveStart:Response(410001025, @{}) error:&error] == nil, @"业务拒绝应失败");
        NSCAssert(error.code == 410001025 && [error.localizedDescription isEqualToString:@"Agent rejected"],
                  @"应保留后台错误信息");
        NSCAssert(stopped.count == 0, @"失败时没有实例需要停止");

        ZegoVideoCallAgent *cancelled = [[ZegoVideoCallAgent alloc] initWithStop:stop];
        [cancelled cancel];
        error = nil;
        NSCAssert([cancelled receiveStart:Response(0, data) error:&error] == nil && error == nil,
                  @"取消后不应接管迟到的实例");
        [cancelled cancel];
        NSCAssert([stopped isEqualToArray:@[@"instance"]], @"迟到的实例只停止一次");

        [stopped removeAllObjects];
        ZegoVideoCallAgent *malformed = [[ZegoVideoCallAgent alloc] initWithStop:stop];
        error = nil;
        NSCAssert([malformed receiveStart:Response(0, @{@"agent_instance_id": @"instance",
                                                        @"agent_stream_id": @123}) error:&error] == nil && error,
                  @"无有效拉流 ID 时应报错");
        NSCAssert([stopped isEqualToArray:@[@"instance"]], @"释放不可播放的实例");

        [stopped removeAllObjects];
        ZegoVideoCallAgent *connected = [[ZegoVideoCallAgent alloc] initWithStop:stop];
        error = nil;
        NSCAssert([[connected receiveStart:Response(0, data) error:&error] isEqualToString:@"agent-stream"] && !error,
                  @"应交付 Agent 的流 ID");
        [connected cancel];
        [connected cancel];
        NSCAssert([stopped isEqualToArray:@[@"instance"]], @"正常结束也只停止一次");
    }
    return 0;
}
