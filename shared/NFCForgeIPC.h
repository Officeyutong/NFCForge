// Shared XPC RPC contract between NFCForge clients (CLI/App) and NFCForgeNFCD tweak inside nfcd
#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

static NSString * const kNFCForgeMachServicePrimary = @"com.apple.nfcd.hwmanager";
static NSString * const kNFCForgeEntitlementExtension = @"com.nfcforge.nfcd.extension";

// Request keys
static NSString * const kNFCForgeReqAction      = @"action";
static NSString * const kNFCForgeReqTarget      = @"target";      // @"primary" (default) or @"magsafe"
static NSString * const kNFCForgeReqParams      = @"params";

// Response keys
static NSString * const kNFCForgeRespOK         = @"ok";
static NSString * const kNFCForgeRespError      = @"error";
static NSString * const kNFCForgeRespData       = @"data";
static NSString * const kNFCForgeRespStatusCode = @"statusCode";

// Supported actions implemented by NFCForgeNFCD.dylib inside nfcd
static NSString * const kNFCForgeActPing               = @"ping";
static NSString * const kNFCForgeActStatus             = @"status";
static NSString * const kNFCForgeActSetExtendedPolling = @"set_extended_polling";
static NSString * const kNFCForgeActClearExtendedPoll  = @"clear_extended_polling";
static NSString * const kNFCForgeActSetCEListenParams  = @"set_ce_listen_params";
static NSString * const kNFCForgeActClearCEListen      = @"clear_ce_listen_params";
static NSString * const kNFCForgeActSetRFGain          = @"set_rf_gain";
static NSString * const kNFCForgeActAntennaSelfTest    = @"antenna_selftest";
static NSString * const kNFCForgeActSetTypeADataRate   = @"set_typea_datarate";
static NSString * const kNFCForgeActRestartDiscovery   = @"restart_discovery";
static NSString * const kNFCForgeActSetRadioEnabled    = @"set_radio_enabled";
static NSString * const kNFCForgeActSetChipscope       = @"set_chipscope";
static NSString * const kNFCForgeActGetRoutingInfo     = @"get_routing_info";

// Custom selector injected into NFHardwareManagerInterface & _NFHardwareManager
@protocol NFCForgeDaemonExtension <NSObject>
- (void)nfcforge_handleRequest:(NSDictionary *)request reply:(void (^)(NSDictionary *response))reply;
@end

NS_ASSUME_NONNULL_END
