//
//  ZegoAIServiceCommonResponse.m
//  ai_agent_uikit
//
//  Created by AI on 2024/7/14.
//

#import "ZegoAIServiceCommonResponse.h"

@implementation ZegoAIServiceCommonResponse

+ (instancetype)responseWithHTTPStatus:(NSInteger)status data:(NSData *)data {
    ZegoAIServiceCommonResponse *response = [self new];
    id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    NSDictionary *dict = [json isKindOfClass:NSDictionary.class] ? json : nil;
    NSNumber *code = [dict[@"code"] isKindOfClass:NSNumber.class] ? dict[@"code"] : nil;
    NSInteger businessCode = code.integerValue;

    if (status != 200 && businessCode == 0) {
        response.code = status;
        response.message = [NSString stringWithFormat:@"服务器错误: %ld", (long)status];
    } else if (!code) {
        response.code = -2;
        response.message = @"解析响应数据失败";
    } else {
        // 解析响应数据
        response.code = businessCode;
        response.message = [dict[@"message"] isKindOfClass:NSString.class] ? dict[@"message"] : nil;
        id requestId = dict[@"request_id"] ?: dict[@"requestId"];
        response.requestId = [requestId isKindOfClass:NSString.class] ? requestId : nil;
        response.data = dict;
    }
    return response;
}

- (BOOL)isSuccess {
    return self.code == 0;
}

- (void)applyToRequest:(NSMutableURLRequest *)request {
    // 通常这个方法在基类中是空实现，由子类重写
    // 因为响应对象本身一般不需要设置请求的头部信息
}

@end

@implementation ZegoAIServiceCommonHeader

- (void)applyToRequest:(NSMutableURLRequest *)request {
    // 设置 Content-Type 为 application/json
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    
    // 可以在这里添加更多通用的头部设置，如认证信息等
    // [request setValue:@"Bearer xxx" forHTTPHeaderField:@"Authorization"];
}

@end 
