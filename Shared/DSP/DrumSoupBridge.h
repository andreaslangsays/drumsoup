#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import "DrumSoupParameters.h"

NS_ASSUME_NONNULL_BEGIN

@interface DrumSoupStepSnapshot : NSObject
@property (nonatomic) BOOL active;
@property (nonatomic) BOOL accent;
@property (nonatomic) BOOL color;
@property (nonatomic) NSInteger velocity;
@property (nonatomic) NSInteger shiftTiming;
@property (nonatomic) NSInteger stepRepeat;
@property (nonatomic, copy) NSDictionary<NSNumber *, NSNumber *> *plocks;
@end

@interface DrumSoupTrackSnapshot : NSObject
@property (nonatomic) NSInteger length;
@property (nonatomic) float swing;
@property (nonatomic) BOOL swingCurrentTrack;
@property (nonatomic) float randomAmount;
@property (nonatomic) BOOL randomCurrentTrack;
@property (nonatomic, copy) NSArray<DrumSoupStepSnapshot *> *steps;
@end

@interface DrumSoupPatternSnapshot : NSObject
@property (nonatomic) NSInteger length;
@property (nonatomic) DrumSoupTimeDivision timeDivision;
@property (nonatomic) BOOL polyrhythm;
@property (nonatomic) float tempoBPM;
@property (nonatomic) float swing;
@property (nonatomic) float randomAmount;
@property (nonatomic, copy) NSArray<DrumSoupTrackSnapshot *> *tracks;
@end

@interface DrumSoupDeviceSettingsSnapshot : NSObject
@property (nonatomic) DrumSoupSyncMode syncMode;
@property (nonatomic) BOOL globalBPM;
@property (nonatomic) BOOL waitToLoadPattern;
@property (nonatomic) BOOL nextBankImmediate;
@property (nonatomic) DrumSoupPauseMode pauseMode;
@property (nonatomic) DrumSoupMuteSoloMode muteSoloMode;
@property (nonatomic) NSInteger accentVelocityThreshold;
@property (nonatomic) BOOL stepRepeatRandomizer;
@property (nonatomic) float stepRepeatProbability;
@property (nonatomic) DrumSoupMetroDivision metroDivision;
@property (nonatomic) BOOL unquantizedRecord;
@property (nonatomic) BOOL localControl;
@property (nonatomic) BOOL removeMultiOutFromMix;
@property (nonatomic) BOOL multiOutExtendedMode;
@property (nonatomic) NSInteger midiChannel;
@property (nonatomic, copy) NSArray<NSNumber *> *drumMapNormal;
@property (nonatomic, copy) NSArray<NSNumber *> *drumMapColor;
@end

@interface DrumSoupEngineBridge : NSObject

- (instancetype)init;
- (void)resetWithSampleRate:(double)sampleRate;
- (double)sampleRate;

// Realtime-safe AUv3 render block (no Swift/ObjC allocations on audio thread!)
- (void)setBusEnabled:(BOOL)enabled forBus:(NSInteger)busIndex;
- (AUInternalRenderBlock)createInternalRenderBlockWithTransportBlock:(nullable AUHostTransportStateBlock)transportBlock
                                                 musicalContextBlock:(nullable AUHostMusicalContextBlock)musicalContextBlock;

// Offline / test rendering helpers
- (void)renderFrames:(NSInteger)frameCount
          mixLeft:(float *)mixL
         mixRight:(float *)mixR
         kickLeft:(nullable float *)kickL
       snaresLeft:(nullable float *)snaresL
         hatsLeft:(nullable float *)hatsL
           fmLeft:(nullable float *)fmL
       hostPlaying:(BOOL)hostPlaying
          hostBPM:(double)hostBPM
         hostBeat:(double)hostBeat
        hostValid:(BOOL)hostValid;

- (void)renderTenBusFrames:(NSInteger)frameCount
                   mixLeft:(float *)mixL
                  mixRight:(float *)mixR
                  kickLeft:(nullable float *)kickL
                snare1Left:(nullable float *)snare1L
                snare2Left:(nullable float *)snare2L
                 tomHiLeft:(nullable float *)tomHiL
                tomLowLeft:(nullable float *)tomLowL
                cymbalLeft:(nullable float *)cymbalL
               cowbellLeft:(nullable float *)cowbellL
                  hatsLeft:(nullable float *)hatsL
                    fmLeft:(nullable float *)fmL;

// Parameters
- (void)setParameter:(DrumSoupParamID)paramID value:(float)value;
- (float)getParameter:(DrumSoupParamID)paramID;
+ (float)defaultValueForParameter:(DrumSoupParamID)paramID;

// Transport & Live Play
- (void)setPlaying:(BOOL)playing;
- (BOOL)isPlaying;
- (void)stop;
- (void)allNotesOff;
- (void)setRecording:(BOOL)recording;
- (BOOL)isRecording;
- (void)setLiveEraseHeld:(BOOL)held;
- (void)setPad:(NSInteger)instrument held:(BOOL)held;
- (void)triggerPad:(NSInteger)instrument
          velocity:(float)velocity
       forceAccent:(BOOL)forceAccent
        forceColor:(BOOL)forceColor
     recordIfArmed:(BOOL)recordIfArmed;
- (void)sendMIDINoteOnChannel:(uint8_t)channel note:(uint8_t)note velocity:(uint8_t)velocity;

// Telemetry (lock-free atomic reads)
- (NSInteger)activeBank;
- (NSInteger)activePattern;
- (NSInteger)pendingBank;
- (NSInteger)pendingPattern;
- (NSInteger)activeSong;
- (NSInteger)currentSongStep;
- (BOOL)isSongMode;
- (NSInteger)currentMasterStep;
- (NSInteger)currentTrackStep:(NSInteger)track;
- (uint32_t)padFlashCounter:(NSInteger)instrument;
- (float)peakMeterMix;
- (void)decayMeters;

// Pattern & Step Editing
- (DrumSoupPatternSnapshot *)snapshotCurrentPattern;
- (BOOL)patternHasEventsInBank:(NSInteger)bank pattern:(NSInteger)pattern;
- (BOOL)bankHasEvents:(NSInteger)bank;
- (void)setStepActive:(BOOL)active accent:(BOOL)accent forTrack:(NSInteger)track step:(NSInteger)step;
- (void)setStepColor:(BOOL)color forTrack:(NSInteger)track step:(NSInteger)step;
- (void)setStepVelocity:(NSInteger)velocity forTrack:(NSInteger)track step:(NSInteger)step;
- (void)setStepShiftTiming:(NSInteger)shift forTrack:(NSInteger)track step:(NSInteger)step;
- (void)setTrackShiftTimingAll:(NSInteger)shift forTrack:(NSInteger)track;
- (void)setStepRepeat:(NSInteger)repeat forTrack:(NSInteger)track step:(NSInteger)step;
- (void)setStepPLockParam:(DrumSoupParamID)paramID value:(float)value forTrack:(NSInteger)track step:(NSInteger)step;
- (void)removeStepPLockParam:(DrumSoupParamID)paramID forTrack:(NSInteger)track step:(NSInteger)step;
- (void)clearStepPLocksForTrack:(NSInteger)track step:(NSInteger)step;

// Pattern / Track / Bank / Song Operations
- (void)setPatternLength:(NSInteger)length forTrack:(NSInteger)track;
- (void)extendCurrentPattern;
- (void)setTimeDivision:(DrumSoupTimeDivision)div;
- (void)setTrackSwing:(float)swing currentTrackEnabled:(BOOL)enabled forTrack:(NSInteger)track;
- (void)setTrackRandom:(float)random currentTrackEnabled:(BOOL)enabled forTrack:(NSInteger)track;
- (void)copyTrackFromBank:(NSInteger)srcBank pattern:(NSInteger)srcPat track:(NSInteger)srcTrack
                   toBank:(NSInteger)dstBank pattern:(NSInteger)dstPat track:(NSInteger)dstTrack;
- (void)eraseTrack:(NSInteger)track;
- (void)copyPatternFromBank:(NSInteger)srcBank pattern:(NSInteger)srcPat
                     toBank:(NSInteger)dstBank pattern:(NSInteger)dstPat;
- (void)erasePatternInBank:(NSInteger)bank pattern:(NSInteger)pattern;
- (void)copyBank:(NSInteger)srcBank toBank:(NSInteger)dstBank;
- (void)eraseBank:(NSInteger)bank;

// Save & Revert
- (void)saveCurrentPattern;
- (void)saveCurrentBank;
- (void)saveSongs;
- (void)revertCurrentPattern;
- (void)revertCurrentBank;
- (void)revertSongs;

// Songs
- (NSArray<NSDictionary<NSString *, NSNumber *> *> *)entriesForSong:(NSInteger)songIndex;
- (void)setEntries:(NSArray<NSDictionary<NSString *, NSNumber *> *> *)entries forSong:(NSInteger)songIndex;
- (void)eraseSong:(NSInteger)songIndex;

// Device Settings
- (DrumSoupDeviceSettingsSnapshot *)deviceSettings;
- (void)applyDeviceSettings:(DrumSoupDeviceSettingsSnapshot *)settings;

// Full State Serialization (for AUv3 fullState & Preset JSON export/import)
- (NSDictionary<NSString *, id> *)exportFullStateDictionary;
- (void)importFullStateDictionary:(NSDictionary<NSString *, id> *)dict;
- (void)loadFactoryPreset;

@end

NS_ASSUME_NONNULL_END
