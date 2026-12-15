#import "SceneDelegate.h"
#import "ios_uikit_bridge.h"
#import "utils.h"
#import "installer/modpack/ModrinthAPI.h"
#import "MinecraftResourceDownloadTask.h"
#import "PLProfiles.h"

extern UIWindow *mainWindow;

// Ply: keep the auto-import download task alive while its downloads finish
static MinecraftResourceDownloadTask *plyAutoImportTask;

@interface SceneDelegate ()

@end

@implementation SceneDelegate


- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    UIWindowScene *windowScene = (UIWindowScene *)scene;
    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    self.window.frame = windowScene.coordinateSpace.bounds;
    mainWindow = self.window;
    launchInitialViewController(self.window);
    [self.window makeKeyAndVisible];
    [self plyAutoImportModpackIfFirstLaunch];
}

// Ply: profiles created by earlier builds used the wrong NeoForge version id
// ("<minecraft>-neoforge-<version>"); the NeoForge installer generates
// "neoforge-<version>", so rewrite the stored id once (idempotent)
- (void)plyFixNeoForgeProfileVersionId {
    NSMutableDictionary *profiles = PLProfiles.current.profiles;
    NSDictionary *profile = profiles[@"Create: Fly High"];
    if (![profile isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSString *versionId = profile[@"lastVersionId"];
    if (![versionId isKindOfClass:[NSString class]]) {
        return;
    }
    NSRange marker = [versionId rangeOfString:@"-neoforge-"];
    if (marker.location == NSNotFound) {
        return;
    }
    NSString *neoforgeVersion = [versionId substringFromIndex:marker.location + marker.length];
    NSMutableDictionary *fixedProfile = [profile mutableCopy];
    fixedProfile[@"lastVersionId"] = [NSString stringWithFormat:@"neoforge-%@", neoforgeVersion];
    if ([profiles isKindOfClass:[NSMutableDictionary class]]) {
        profiles[@"Create: Fly High"] = fixedProfile;
    } else {
        NSMutableDictionary *mutableProfiles = [profiles mutableCopy];
        mutableProfiles[@"Create: Fly High"] = fixedProfile;
        PLProfiles.current.profileDict[@"profiles"] = mutableProfiles;
    }
    [PLProfiles.current save];
    NSLog(@"[PlyAutoImport] fixed NeoForge profile version id: %@ -> neoforge-%@", versionId, neoforgeVersion);
}

// Ply: on first launch, import the bundled Create: Fly High modpack in the background
- (void)plyAutoImportModpackIfFirstLaunch {
    [self plyFixNeoForgeProfileVersionId];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"ply_modpack_imported"]) {
        return;
    }
    NSString *mrpackPath = [[NSBundle mainBundle] pathForResource:@"create-fly-high" ofType:@"mrpack"];
    if (!mrpackPath) {
        NSLog(@"[PlyAutoImport] create-fly-high.mrpack not found in bundle");
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"create-fly-high.mrpack"];
        [fm removeItemAtPath:tmpPath error:nil];
        if (![fm copyItemAtPath:mrpackPath toPath:tmpPath error:nil]) {
            NSLog(@"[PlyAutoImport] failed to copy mrpack to temp");
            return;
        }
        // Profile icon: reuse the bundled app icon so the created profile has a valid icon
        NSString *iconSrc = [[NSBundle mainBundle] pathForResource:@"AppIcon60x60@2x" ofType:@"png"];
        if (iconSrc) {
            [fm copyItemAtPath:iconSrc toPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"icon.png"] error:nil];
        }
        __block BOOL failed = NO;
        plyAutoImportTask = [MinecraftResourceDownloadTask new];
        plyAutoImportTask.handleError = ^{
            failed = YES;
        };
        ModrinthAPI *api = [[ModrinthAPI alloc] initWithURL:@"https://api.modrinth.com/v2"];
        const char *gameDir = getenv("GAME_DIR");
        if (!gameDir) {
            NSLog(@"[PlyAutoImport] GAME_DIR is not set, skipping import");
            return;
        }
        NSString *destPath = [NSString stringWithFormat:@"%s/custom_gamedir/create_fly_high", gameDir];
        [plyAutoImportTask prepareForDownload];
        @try {
            [api downloader:plyAutoImportTask submitDownloadTasksFromPackage:tmpPath toPath:destPath];
        } @catch (NSException *exception) {
            // Auto-import must never take the launcher down with it
            NSLog(@"[PlyAutoImport] import failed with exception %@: %@", exception.name, exception.reason);
            failed = YES;
        }
        if (!failed) {
            [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"ply_modpack_imported"];
            [[NSUserDefaults standardUserDefaults] synchronize];
            NSLog(@"[PlyAutoImport] Create: Fly High import submitted");
        }
    });
}


- (void)sceneDidDisconnect:(UIScene *)scene {
    // Called as the scene is being released by the system.
    // This occurs shortly after the scene enters the background, or when its session is discarded.
    // Release any resources associated with this scene that can be re-created the next time the scene connects.
    // The scene may re-connect later, as its session was not neccessarily discarded (see `application:didDiscardSceneSessions` instead).
}


- (void)sceneDidBecomeActive:(UIScene *)scene {
    // Called when the scene has moved from an inactive state to an active state.
    // Use this method to restart any tasks that were paused (or not yet started) when the scene was inactive.
}


- (void)sceneWillResignActive:(UIScene *)scene {
    // Called when the scene will move from an active state to an inactive state.
    // This may occur due to temporary interruptions (ex. an incoming phone call).
}


- (void)sceneWillEnterForeground:(UIScene *)scene {
    // Called as the scene transitions from the background to the foreground.
    // Use this method to undo the changes made on entering the background.
}


- (void)sceneDidEnterBackground:(UIScene *)scene {
    // Called as the scene transitions from the foreground to the background.
    // Use this method to save data, release shared resources, and store enough scene-specific state information
    // to restore the scene back to its current state.
    CallbackBridge_pauseGameIfNeed();
}

@end
