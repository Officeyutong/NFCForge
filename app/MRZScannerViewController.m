#import "MRZScannerViewController.h"
#import "NFCForgeUI.h"
#import "NFCForgePassportCore.h"
#import <AVFoundation/AVFoundation.h>
#import <Vision/Vision.h>

@interface MRZScannerViewController () <AVCaptureVideoDataOutputSampleBufferDelegate>
@property (nonatomic, strong) AVCaptureSession *captureSession;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;
@property (nonatomic, strong) dispatch_queue_t videoQueue;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIView *guideBox;
@property (nonatomic, strong) UIButton *torchBtn;
@property (nonatomic) BOOL isProcessingFrame;
@property (nonatomic) BOOL delivered;
@property (nonatomic, copy) NSString *lastCandidateKey;
@property (nonatomic) NSInteger stableHits;
@end

@implementation MRZScannerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"相机扫描机读码 (MRZ)";
    self.view.backgroundColor = [UIColor blackColor];
    self.videoQueue = dispatch_queue_create("com.nfcforge.mrz.ocr", DISPATCH_QUEUE_SERIAL);

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(closeTap)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"flashlight.off.fill"]
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(toggleTorch)];

    [self setupOverlayUI];
    [self checkCameraAndStart];
}

- (void)setupOverlayUI {
    self.guideBox = [[UIView alloc] init];
    self.guideBox.translatesAutoresizingMaskIntoConstraints = NO;
    self.guideBox.layer.cornerRadius = 14;
    self.guideBox.layer.borderWidth = 2.5;
    self.guideBox.layer.borderColor = [NFCForgeTheme accentCyan].CGColor;
    self.guideBox.backgroundColor = [[NFCForgeTheme accentCyan] colorWithAlphaComponent:0.08];
    [self.view addSubview:self.guideBox];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.text = @"将护照或通行证底部的机读码 (MRZ) 水平对准框内";
    self.statusLabel.textColor = [UIColor whiteColor];
    self.statusLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.65];
    self.statusLabel.layer.cornerRadius = 12;
    self.statusLabel.layer.masksToBounds = YES;
    [self.view addSubview:self.statusLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.guideBox.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:20],
        [self.guideBox.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.guideBox.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [self.guideBox.heightAnchor constraintEqualToConstant:110],

        [self.statusLabel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-28],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
        [self.statusLabel.heightAnchor constraintGreaterThanOrEqualToConstant:48],
    ]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.previewLayer.frame = self.view.bounds;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopSession];
}

- (void)checkCameraAndStart {
    AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (st == AVAuthorizationStatusAuthorized) {
        [self startCameraSession];
    } else if (st == AVAuthorizationStatusNotDetermined) {
        __weak typeof(self) weakSelf = self;
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (granted) [weakSelf startCameraSession];
                else weakSelf.statusLabel.text = @"未授予相机权限，请在系统设置中允许 NFCForge 使用相机。";
            });
        }];
    } else {
        self.statusLabel.text = @"相机权限被拒，请在系统设置中开启 NFCForge 相机权限。";
    }
}

- (void)startCameraSession {
    AVCaptureDevice *dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!dev) {
        self.statusLabel.text = @"未找到可用后置摄像头。";
        return;
    }
    NSError *err = nil;
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:dev error:&err];
    if (!input) {
        self.statusLabel.text = [NSString stringWithFormat:@"相机启动失败：%@", err.localizedDescription];
        return;
    }

    self.captureSession = [[AVCaptureSession alloc] init];
    self.captureSession.sessionPreset = AVCaptureSessionPresetHigh;
    if ([self.captureSession canAddInput:input]) [self.captureSession addInput:input];

    AVCaptureVideoDataOutput *output = [[AVCaptureVideoDataOutput alloc] init];
    output.alwaysDiscardsLateVideoFrames = YES;
    [output setSampleBufferDelegate:self queue:self.videoQueue];
    if ([self.captureSession canAddOutput:output]) [self.captureSession addOutput:output];

    self.previewLayer = [AVCaptureVideoPreviewLayer layerWithSession:self.captureSession];
    self.previewLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    self.previewLayer.frame = self.view.bounds;
    [self.view.layer insertSublayer:self.previewLayer atIndex:0];

    AVCaptureSession *sess = self.captureSession;
    dispatch_async(self.videoQueue, ^{ [sess startRunning]; });
}

- (void)stopSession {
    AVCaptureSession *sess = self.captureSession;
    self.captureSession = nil;
    if (sess.isRunning) {
        dispatch_async(self.videoQueue, ^{ [sess stopRunning]; });
    }
}

- (void)toggleTorch {
    AVCaptureDevice *dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!dev.hasTorch) return;
    if ([dev lockForConfiguration:nil]) {
        BOOL on = (dev.torchMode != AVCaptureTorchModeOn);
        dev.torchMode = on ? AVCaptureTorchModeOn : AVCaptureTorchModeOff;
        [dev unlockForConfiguration];
        self.navigationItem.rightBarButtonItem.image = [UIImage systemImageNamed:on ? @"flashlight.on.fill" : @"flashlight.off.fill"];
    }
}

- (void)closeTap {
    [self stopSession];
    [self dismissViewControllerAnimated:YES completion:nil];
}

// Validate TD3 check digits on line2 (doc[0..8]+cd[9], dob[13..18]+cd[19], exp[21..26]+cd[27]) to eliminate OCR glitches
static BOOL verifyTD3CheckDigits(NSString *line) {
    NSString *clean = [[line stringByReplacingOccurrencesOfString:@" " withString:@""] uppercaseString];
    if (clean.length < 28) return NO;
    const char *s = clean.UTF8String;
    if (nfc_icao_check_digit(s, 9) != s[9]) return NO;
    if (nfc_icao_check_digit(s + 13, 6) != s[19]) return NO;
    if (nfc_icao_check_digit(s + 21, 6) != s[27]) return NO;
    return YES;
}

- (void)captureOutput:(AVCaptureOutput *)output
didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
       fromConnection:(AVCaptureConnection *)connection {
    if (self.isProcessingFrame || self.delivered) return;
    CVPixelBufferRef pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!pixelBuffer) return;

    self.isProcessingFrame = YES;
    VNRecognizeTextRequest *req = [[VNRecognizeTextRequest alloc] initWithCompletionHandler:^(VNRequest *r, NSError *err) {
        if (!err && !self.delivered) {
            NSMutableArray<NSString *> *mrzLines = [NSMutableArray array];
            for (VNRecognizedTextObservation *obs in r.results) {
                VNRecognizedText *top = [obs topCandidates:1].firstObject;
                if (!top.string.length) continue;
                NSString *clean = [[top.string stringByReplacingOccurrencesOfString:@" " withString:@""] uppercaseString];
                // Common OCR fix: '«' -> '<<'
                clean = [clean stringByReplacingOccurrencesOfString:@"«" withString:@"<<"];
                if (clean.length >= 26 && [clean containsString:@"<"]) {
                    [mrzLines addObject:clean];
                }
            }
            if (mrzLines.count > 0) {
                NSString *joined = [mrzLines componentsJoinedByString:@"\n"];
                char d[32] = {0}, b[16] = {0}, e[16] = {0};
                if (nfc_icao_parse_mrz_input(joined.UTF8String, d, sizeof(d), b, sizeof(b), e, sizeof(e))) {
                    BOOL strongCD = NO;
                    for (NSString *ln in mrzLines) {
                        if (verifyTD3CheckDigits(ln)) { strongCD = YES; break; }
                    }
                    NSString *key = [NSString stringWithFormat:@"%s|%s|%s", d, b, e];
                    if ([key isEqualToString:self.lastCandidateKey]) {
                        self.stableHits++;
                    } else {
                        self.lastCandidateKey = key;
                        self.stableHits = 1;
                    }
                    if (strongCD || self.stableHits >= 2) {
                        self.delivered = YES;
                        NSString *docStr = @(d), *dobStr = @(b), *expStr = @(e);
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [NFCForgeTheme hapticSuccess];
                            self.guideBox.layer.borderColor = [NFCForgeTheme accentEmerald].CGColor;
                            self.statusLabel.text = [NSString stringWithFormat:@"识别成功：%@ · 出生 %@ · 有效 %@", docStr, dobStr, expStr];
                            [self stopSession];
                            void (^cb)(NSString *, NSString *, NSString *, NSString *) = self.onMRZRecognized;
                            [self dismissViewControllerAnimated:YES completion:^{
                                if (cb) cb(docStr, dobStr, expStr, joined);
                            }];
                        });
                    }
                }
            }
        }
        self.isProcessingFrame = NO;
    }];
    req.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
    req.usesLanguageCorrection = NO;
    req.recognitionLanguages = @[@"en-US"];

    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCVPixelBuffer:pixelBuffer
                                                                              orientation:kCGImagePropertyOrientationRight
                                                                                  options:@{}];
    [handler performRequests:@[req] error:nil];
}

@end
