#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*PoilinkSuccessCallback)(int64_t userData);
typedef void (*PoilinkErrorCallback)(int64_t userData, int errorCode, const char* message);
typedef void (*PoilinkRequestSuccessCallback)(int64_t userData);
typedef void (*PoilinkRequestErrorCallback)(int64_t userData, int errorCode, const char* message);
typedef void (*PoilinkRefreshTokenCallback)(int64_t userData, const char* refreshToken);
typedef void (*PoilinkMissionChallengeCallback)(int64_t userData, const char* missionId);
typedef void (*PoilinkRewardReceiveCallback)(int64_t userData, const char* grantId, const char* itemCode, int quantity, const char* missionCode);
typedef void (*PoilinkPointReceiveCallback)(int64_t userData, const char* achievementId, int64_t points, const char* missionCode);

typedef enum {
    POILINK_SHOW_MODE_FULLSCREEN = 0,
    POILINK_SHOW_MODE_EMBEDDED = 1
} PoilinkShowMode;

typedef struct {
    int x;
    int y;
    int width;
    int height;
} EmbeddedFrame;

typedef struct {
    const char* grantId;
    const char* itemCode;
    int         quantity;
    const char* missionCode;
} PoilinkRewardGrant;

typedef void (*PoilinkRewardsReceiveCallback)(int64_t userData, const PoilinkRewardGrant* grants, int count);

typedef struct {
    float volume;
    PoilinkSuccessCallback onClose;
    PoilinkErrorCallback onError;
    PoilinkSuccessCallback onShown;
    PoilinkShowMode showMode;
    EmbeddedFrame embeddedFrame;
    PoilinkMissionChallengeCallback onMissionChallenge;
    PoilinkRewardReceiveCallback onRewardReceive;
    PoilinkRewardsReceiveCallback onRewardsReceive;
    int64_t userData;
    PoilinkSuccessCallback onRelease;
    PoilinkPointReceiveCallback onPointReceive;
} WebPortalOptions;

typedef enum {
    POILINK_CYCLE_UNSPECIFIED = 0,
    POILINK_CYCLE_ONCE        = 1,
    POILINK_CYCLE_DAILY       = 2,
    POILINK_CYCLE_WEEKLY      = 3,
    POILINK_CYCLE_MONTHLY     = 4
} PoilinkCycleType;

typedef enum {
    POILINK_REWARD_UNSPECIFIED    = 0,
    POILINK_REWARD_POINT          = 1,
    POILINK_REWARD_APP_OWNED_ITEM = 2
} PoilinkRewardType;

typedef struct {
    const char* inAppMissionId;
    const char* progressCode;
    const char* title;
    const char* details;
    long long   point;
    int         targetProgress;
    int         currentProgress;
    int         hasAchievement;
    int         isClaimed;
    int         displayOrder;
    PoilinkCycleType  cycleType;
    PoilinkRewardType rewardType;
    const char* rewardItemCode;
    int         rewardItemQuantity;
} PoilinkMissionData;

typedef struct {
    const PoilinkMissionData* missions;
    int                       count;
} PoilinkMissionProgressResult;

typedef void (*PoilinkMissionProgressResultCallback)(int64_t userData, const PoilinkMissionProgressResult* result);

void ShowWebPortal(const WebPortalOptions* options);
void CloseWebPortal(void);
void PreloadWebPortal(const WebPortalOptions* options);
void RefreshWebPortal(void);

#if defined(__ANDROID__)
void SetActivity(void* activity);
#endif

void SetConfig(const char* clientId, const char* clientSecret);

void Initialize(
    int64_t userData,
    PoilinkRequestSuccessCallback onSuccess,
    PoilinkRequestErrorCallback onError
);

void Authenticate(
    const char* appUserId,
    int64_t userData,
    PoilinkRequestSuccessCallback onSuccess,
    PoilinkRequestErrorCallback onError
);

void Unauthenticate(void);

void GetRefreshToken(
    int64_t userData,
    PoilinkRefreshTokenCallback onSuccess,
    PoilinkRequestErrorCallback onError
);

void SetRefreshToken(
    const char* appUserId,
    const char* refreshToken,
    int64_t userData,
    PoilinkRequestSuccessCallback onSuccess,
    PoilinkRequestErrorCallback onError
);

void ProgressMission(
    const char* missionCode,
    int amount,
    int mode,
    int64_t userData,
    PoilinkRequestSuccessCallback onComplete,
    PoilinkRequestErrorCallback onError
);

void ProgressMissionImmediate(
    const char* missionCode,
    int amount,
    int mode,
    const char* idempotencyKey,
    int64_t userData,
    PoilinkMissionProgressResultCallback onSuccess,
    PoilinkRequestErrorCallback onError
);

typedef struct {
    const PoilinkMissionData* items;
    int                       count;
} PoilinkMissionList;

typedef struct {
    PoilinkCycleType  cycleType;
    PoilinkRewardType rewardType;
    const char*       progressCode;
} PoilinkGetMissionListFilter;

PoilinkMissionList GetMissionList(const PoilinkGetMissionListFilter* filter);

typedef struct {
    const char* grantId;
    const char* itemCode;
    int         quantity;
    long long   grantedAtUnixMs;
    const char* missionCode;
} PoilinkPendingItemGrantData;

typedef struct {
    const PoilinkPendingItemGrantData* grants;
    int                                count;
    int                                hasMore;
} PoilinkListPendingItemGrantsResultData;

typedef struct {
    const char* const* markedGrantIds;
    int                markedCount;
    const char* const* alreadyConsumedOrUnknownGrantIds;
    int                alreadyConsumedOrUnknownCount;
} PoilinkMarkItemGrantsConsumedResultData;

typedef void (*PoilinkListPendingItemGrantsCallback)(int64_t userData, const PoilinkListPendingItemGrantsResultData* result);
typedef void (*PoilinkMarkItemGrantsConsumedCallback)(int64_t userData, const PoilinkMarkItemGrantsConsumedResultData* result);

void ListPendingItemGrants(
    int64_t userData,
    PoilinkListPendingItemGrantsCallback onSuccess,
    PoilinkRequestErrorCallback onError
);

void MarkItemGrantsConsumed(
    const char* const* grantIds,
    int                count,
    int64_t            userData,
    PoilinkMarkItemGrantsConsumedCallback onSuccess,
    PoilinkRequestErrorCallback onError
);

#ifdef __cplusplus
}
#endif
