#import "ZegoAIAgentVideoViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <ZegoExpressEngine/ZegoExpressEngine.h>
#import "ZegoAIAgentServiceAPI.h"
#import "ZegoAIAgentSubtitlesMessageDispatcher.h"
#import "ZegoAIAgentSubtitlesTableView.h"

@interface ZegoAIAgentVideoViewController () <ZegoAIAgentAudioEventHandler, ZegoAIAgentSubtitlesEventHandler>
@property (nonatomic, strong) UIView *preview;
@property (nonatomic, strong) UIView *loading;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *cameraOffLabel;
@property (nonatomic, strong) UITextView *infoPanel;
@property (nonatomic, strong) ZegoAIAgentSubtitlesTableView *subtitles;
@property (nonatomic) BOOL requestedPermissions;
@property (nonatomic) BOOL started;
@property (nonatomic) BOOL closing;
@property (nonatomic) BOOL cameraOn;
@property (nonatomic) BOOL microphoneOn;
@property (nonatomic) BOOL usingFrontCamera;
@end

@implementation ZegoAIAgentVideoViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.whiteColor;
    self.cameraOn = YES;
    self.microphoneOn = YES;
    [self setupViews];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.requestedPermissions) return;
    self.requestedPermissions = YES;

    __weak typeof(self) weakSelf = self;
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL cameraGranted) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL micGranted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (weakSelf.closing) return;
                if (cameraGranted && micGranted) {
                    [weakSelf startCall];
                } else {
                    [weakSelf finishWithMessage:@"视频通话需要摄像头和麦克风权限。"];
                }
            });
        }];
    }];
}

- (void)setupViews {
    UIButton *infoButton = [self button:@"ⓘ Info" action:@selector(toggleInfo)];
    UILabel *title = [[UILabel alloc] init];
    title.text = @"Video Call";
    title.font = [UIFont boldSystemFontOfSize:20];
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[title, infoButton]];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.text = @"Agent • Idle";
    self.statusLabel.font = [UIFont boldSystemFontOfSize:15];
    self.statusLabel.textColor = [UIColor colorWithRed:.13 green:.33 blue:.72 alpha:1];
    UILabel *tip = [[UILabel alloc] init];
    tip.text = @"Show something and ask me.";
    tip.font = [UIFont systemFontOfSize:13];
    tip.textColor = UIColor.darkGrayColor;
    UIStackView *status = [[UIStackView alloc] initWithArrangedSubviews:@[self.statusLabel, tip]];
    status.axis = UILayoutConstraintAxisVertical;
    status.spacing = 4;
    status.layoutMargins = UIEdgeInsetsMake(8, 10, 8, 10);
    status.layoutMarginsRelativeArrangement = YES;
    status.backgroundColor = [UIColor colorWithRed:.95 green:.97 blue:1 alpha:1];
    status.layer.cornerRadius = 10;

    UIView *previewArea = [[UIView alloc] init];
    previewArea.backgroundColor = [UIColor colorWithRed:.91 green:.93 blue:.96 alpha:1];
    previewArea.layer.cornerRadius = 10;
    previewArea.clipsToBounds = YES;
    self.preview = [[UIView alloc] init];
    self.preview.translatesAutoresizingMaskIntoConstraints = NO;
    [previewArea addSubview:self.preview];

    self.cameraOffLabel = [[UILabel alloc] init];
    self.cameraOffLabel.text = @"Your camera is off.";
    self.cameraOffLabel.textAlignment = NSTextAlignmentCenter;
    self.cameraOffLabel.backgroundColor = previewArea.backgroundColor;
    self.cameraOffLabel.hidden = YES;
    self.cameraOffLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [previewArea addSubview:self.cameraOffLabel];

    self.subtitles = [[ZegoAIAgentSubtitlesTableView alloc] initWithFrame:CGRectZero];
    self.subtitles.translatesAutoresizingMaskIntoConstraints = NO;
    self.subtitles.showsSpeakerNames = YES;
    self.subtitles.colors.otherBackgroundColor = previewArea.backgroundColor;
    [previewArea addSubview:self.subtitles];

    self.infoPanel = [[UITextView alloc] init];
    self.infoPanel.editable = NO;
    self.infoPanel.selectable = YES;
    self.infoPanel.hidden = YES;
    self.infoPanel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.infoPanel.backgroundColor = status.backgroundColor;
    self.infoPanel.textColor = UIColor.blackColor;
    self.infoPanel.layer.cornerRadius = 8;
    self.infoPanel.translatesAutoresizingMaskIntoConstraints = NO;
    [previewArea addSubview:self.infoPanel];

    UIButton *microphone = [self button:@"Mic On" action:@selector(toggleMicrophone:)];
    UIButton *camera = [self button:@"Camera On" action:@selector(toggleCamera:)];
    UIButton *switchCamera = [self button:@"Switch Camera" action:@selector(switchCamera)];
    BOOL hasFront = [self hasCameraAtPosition:AVCaptureDevicePositionFront];
    BOOL hasBack = [self hasCameraAtPosition:AVCaptureDevicePositionBack];
    self.usingFrontCamera = hasFront;
    switchCamera.enabled = hasFront && hasBack;
    UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[microphone, camera, switchCamera]];
    controls.spacing = 6;
    controls.distribution = UIStackViewDistributionFillEqually;

    UIButton *end = [self button:@"End Call" action:@selector(close)];
    end.backgroundColor = [UIColor colorWithRed:.85 green:.24 blue:.29 alpha:1];
    [end setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];

    UIStackView *body = [[UIStackView alloc] initWithArrangedSubviews:@[bar, status, previewArea, controls]];
    if (!switchCamera.enabled) {
        UILabel *unavailable = [[UILabel alloc] init];
        unavailable.text = @"Switch Camera is unavailable on this device.";
        unavailable.font = [UIFont systemFontOfSize:12];
        unavailable.textColor = UIColor.darkGrayColor;
        unavailable.numberOfLines = 0;
        [body addArrangedSubview:unavailable];
    }
    [body addArrangedSubview:end];
    body.axis = UILayoutConstraintAxisVertical;
    body.spacing = 8;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:body];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    NSLayoutConstraint *fillPreview = [self.preview.heightAnchor constraintEqualToAnchor:previewArea.heightAnchor];
    fillPreview.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [body.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [body.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [body.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [body.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
        [previewArea.heightAnchor constraintGreaterThanOrEqualToConstant:100],
        [self.preview.centerXAnchor constraintEqualToAnchor:previewArea.centerXAnchor],
        [self.preview.centerYAnchor constraintEqualToAnchor:previewArea.centerYAnchor],
        [self.preview.widthAnchor constraintLessThanOrEqualToAnchor:previewArea.widthAnchor],
        [self.preview.heightAnchor constraintLessThanOrEqualToAnchor:previewArea.heightAnchor],
        [self.preview.widthAnchor constraintEqualToAnchor:self.preview.heightAnchor multiplier:9.0 / 16.0],
        fillPreview,
        [self.cameraOffLabel.leadingAnchor constraintEqualToAnchor:previewArea.leadingAnchor],
        [self.cameraOffLabel.trailingAnchor constraintEqualToAnchor:previewArea.trailingAnchor],
        [self.cameraOffLabel.topAnchor constraintEqualToAnchor:previewArea.topAnchor],
        [self.cameraOffLabel.bottomAnchor constraintEqualToAnchor:previewArea.bottomAnchor],
        [self.subtitles.leadingAnchor constraintEqualToAnchor:previewArea.leadingAnchor],
        [self.subtitles.trailingAnchor constraintEqualToAnchor:previewArea.trailingAnchor],
        [self.subtitles.bottomAnchor constraintEqualToAnchor:previewArea.bottomAnchor],
        [self.subtitles.heightAnchor constraintEqualToAnchor:previewArea.heightAnchor multiplier:.5],
        [self.infoPanel.leadingAnchor constraintEqualToAnchor:previewArea.leadingAnchor constant:8],
        [self.infoPanel.trailingAnchor constraintEqualToAnchor:previewArea.trailingAnchor constant:-8],
        [self.infoPanel.topAnchor constraintEqualToAnchor:previewArea.topAnchor constant:8],
        [self.infoPanel.heightAnchor constraintEqualToAnchor:previewArea.heightAnchor multiplier:.48],
        [controls.heightAnchor constraintEqualToConstant:44],
        [end.heightAnchor constraintEqualToConstant:44],
    ]];

    self.loading = [[UIView alloc] initWithFrame:self.view.bounds];
    self.loading.backgroundColor = UIColor.whiteColor;
    self.loading.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.loading];
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [spinner startAnimating];
    UILabel *waiting = [[UILabel alloc] init];
    waiting.text = @"Connecting...";
    UIStackView *progress = [[UIStackView alloc] initWithArrangedSubviews:@[spinner, waiting, [self button:@"Cancel" action:@selector(close)]]];
    progress.axis = UILayoutConstraintAxisVertical;
    progress.alignment = UIStackViewAlignmentCenter;
    progress.spacing = 12;
    progress.translatesAutoresizingMaskIntoConstraints = NO;
    [self.loading addSubview:progress];
    [NSLayoutConstraint activateConstraints:@[
        [progress.centerXAnchor constraintEqualToAnchor:self.loading.centerXAnchor],
        [progress.centerYAnchor constraintEqualToAnchor:self.loading.centerYAnchor],
    ]];
}

- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    button.contentEdgeInsets = UIEdgeInsetsMake(8, 8, 8, 8);
    button.backgroundColor = [UIColor colorWithRed:.95 green:.96 blue:.98 alpha:1];
    button.layer.cornerRadius = 8;
    [button setTitle:title forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (BOOL)hasCameraAtPosition:(AVCaptureDevicePosition)position {
    return [AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera
                                               mediaType:AVMediaTypeVideo position:position] != nil;
}

- (void)startCall {
    self.started = YES;
    ZegoAIAgentSubtitlesMessageDispatcher *dispatcher = ZegoAIAgentSubtitlesMessageDispatcher.sharedInstance;
    [dispatcher resetAgentStatusForNewSession];
    [dispatcher registerEventHandler:self];

    ZegoAIAgentServiceAPI *service = ZegoAIAgentServiceAPI.sharedInstance;
    [service registerAudioEventHandler:self];
    __weak typeof(self) weakSelf = self;
    [service startVideoWithPreview:self.preview frontCamera:self.usingFrontCamera disconnected:^{
        [weakSelf finishWithMessage:@"Connection lost."];
    } completion:^(NSError *error) {
        if (error) {
            [weakSelf finishWithMessage:[NSString stringWithFormat:@"%@ (%ld)", error.localizedDescription, (long)error.code]];
            return;
        }
        weakSelf.loading.hidden = YES;
        [weakSelf updateInfo];
    }];
}

- (void)updateInfo {
    ZegoAIAgentServiceAPI *service = ZegoAIAgentServiceAPI.sharedInstance;
    self.infoPanel.text = [NSString stringWithFormat:@"room_id: %@\nuser_id: %@\nuser_stream_id: %@\nagent_user_id: %@",
                           service.getRoomId, service.getUserId, service.getUserStreamId, service.getAgentUserId ?: @"—"];
}

- (void)toggleInfo {
    [self updateInfo];
    self.infoPanel.hidden = !self.infoPanel.isHidden;
}

- (void)toggleMicrophone:(UIButton *)button {
    self.microphoneOn = !self.microphoneOn;
    [ZegoExpressEngine.sharedEngine muteMicrophone:!self.microphoneOn];
    [button setTitle:self.microphoneOn ? @"Mic On" : @"Mic Off" forState:UIControlStateNormal];
}

- (void)toggleCamera:(UIButton *)button {
    self.cameraOn = !self.cameraOn;
    [ZegoExpressEngine.sharedEngine enableCamera:self.cameraOn];
    self.cameraOffLabel.hidden = self.cameraOn;
    [button setTitle:self.cameraOn ? @"Camera On" : @"Camera Off" forState:UIControlStateNormal];
}

- (void)switchCamera {
    self.usingFrontCamera = !self.usingFrontCamera;
    [ZegoExpressEngine.sharedEngine useFrontCamera:self.usingFrontCamera];
}

- (void)close {
    [self finishWithMessage:nil];
}

- (void)finishWithMessage:(NSString *)message {
    if (self.closing) return;
    self.closing = YES;
    void (^finish)(void) = ^{
        if (!message.length) {
            [self dismissViewControllerAnimated:YES completion:nil];
            return;
        }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Video Call" message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self dismissViewControllerAnimated:YES completion:nil];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    };

    if (self.started) {
        [ZegoAIAgentSubtitlesMessageDispatcher.sharedInstance unregisterEventHandler:self];
        [ZegoAIAgentServiceAPI.sharedInstance registerAudioEventHandler:nil];
        [ZegoAIAgentServiceAPI.sharedInstance stopVideoWithCompletion:finish];
    } else {
        finish();
    }
}

- (void)onRecvExperimentalAPI:(NSString *)content {
    [ZegoAIAgentSubtitlesMessageDispatcher.sharedInstance handleExpressExperimentalAPIContent:content];
}

- (void)onRecvAsrChatMsg:(ZegoAIAgentAudioSubtitlesMessage *)message {
    [self.subtitles handleRecvAsrMessage:message];
}

- (void)onRecvLLMChatMsg:(ZegoAIAgentAudioSubtitlesMessage *)message {
    [self.subtitles handleRecvLLMMessage:message];
}

- (void)onRecvChatStateChange:(ZegoAIAgentSessionState)state {
    NSString *text = @"Idle";
    switch (state) {
        case SubtitlesSessionState_AI_LISTEN: text = @"Listening"; break;
        case SubtitlesSessionState_AI_THINKING: text = @"Thinking"; break;
        case SubtitlesSessionState_AI_SPEAKING: text = @"Speaking"; break;
        default: break;
    }
    self.statusLabel.text = [@"Agent • " stringByAppendingString:text];
}

- (void)onExpressExperimentalAPIContent:(NSString *)content {
    // 已由字幕分发器解析。
}

@end
