#!/usr/bin/env python3
import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
PROJ_DIR = os.path.join(ROOT, "DrumSoup.xcodeproj")
SCHEME_DIR = os.path.join(PROJ_DIR, "xcshareddata", "xcschemes")
os.makedirs(SCHEME_DIR, exist_ok=True)


def uid(name: str) -> str:
    return hashlib.sha1(name.encode("utf-8")).hexdigest()[:24].upper()


# File lists relative to ROOT
SHARED_SOURCES = [
    ("Shared/DSP/DrumSoupBridge.mm", "sourcecode.cpp.objcpp"),
    ("Shared/AudioUnit/DrumSoupParameterTree.swift", "sourcecode.swift"),
    ("Shared/AudioUnit/DrumSoupAudioUnit.swift", "sourcecode.swift"),
    ("Shared/AudioUnit/DrumSoupAUViewController.swift", "sourcecode.swift"),
    ("Shared/Model/LocalizationManager.swift", "sourcecode.swift"),
    ("Shared/Model/DrumSoupStore.swift", "sourcecode.swift"),
    ("Shared/Model/KeyboardController.swift", "sourcecode.swift"),
    ("Shared/UI/DrumSoupTheme.swift", "sourcecode.swift"),
    ("Shared/UI/KnobView.swift", "sourcecode.swift"),
    ("Shared/UI/TopControlBar.swift", "sourcecode.swift"),
    ("Shared/UI/StepSequencerBar.swift", "sourcecode.swift"),
    ("Shared/UI/InstrumentRackView.swift", "sourcecode.swift"),
    ("Shared/UI/SettingsAndKeyLearnSheet.swift", "sourcecode.swift"),
    ("Shared/UI/DrumSoupMainView.swift", "sourcecode.swift"),
]

SHARED_HEADERS = [
    ("Shared/DrumSoup-Bridging-Header.h", "sourcecode.c.h"),
    ("Shared/DSP/DrumSoupParameters.h", "sourcecode.c.h"),
    ("Shared/DSP/DrumSoupVoices.hpp", "sourcecode.cpp.h"),
    ("Shared/DSP/DrumSoupSequencer.hpp", "sourcecode.cpp.h"),
    ("Shared/DSP/DrumSoupEngine.hpp", "sourcecode.cpp.h"),
    ("Shared/DSP/DrumSoupBridge.h", "sourcecode.c.h"),
]

APP_SOURCES = [
    ("DrumSoupApp/StandaloneAudioHost.swift", "sourcecode.swift"),
    ("DrumSoupApp/DrumSoupApp.swift", "sourcecode.swift"),
]

APP_META = [
    ("DrumSoupApp/Info.plist", "text.plist.xml"),
    ("DrumSoupApp/DrumSoupApp.entitlements", "text.plist.entitlements"),
]

AU_META = [
    ("DrumSoupAU/Info.plist", "text.plist.xml"),
    ("DrumSoupAU/DrumSoupAU.entitlements", "text.plist.entitlements"),
]

SHARED_RESOURCES = [
    ("Shared/Resources/Locales", "folder"),
    ("Shared/Resources/KeyLayouts", "folder"),
    ("DrumSoupApp/AppIcon.icns", "image.icns"),
]

TEST_SOURCES = [
    ("DrumSoupTests/DrumSoupTests.swift", "sourcecode.swift"),
]

ALL_FILES = SHARED_SOURCES + SHARED_HEADERS + SHARED_RESOURCES + APP_SOURCES + APP_META + AU_META + TEST_SOURCES

# IDs
PROJ_ID = uid("PROJECT")
MAIN_GROUP_ID = uid("MAIN_GROUP")
PRODUCTS_GROUP_ID = uid("PRODUCTS_GROUP")

APP_PRODUCT_ID = uid("PRODUCT_APP")
AU_PRODUCT_ID = uid("PRODUCT_AU")
TEST_PRODUCT_ID = uid("PRODUCT_TEST")

APP_TARGET_ID = uid("TARGET_APP")
AU_TARGET_ID = uid("TARGET_AU")
TEST_TARGET_ID = uid("TARGET_TEST")

APP_SOURCES_PHASE = uid("PHASE_APP_SOURCES")
APP_FRAMEWORKS_PHASE = uid("PHASE_APP_FRAMEWORKS")
APP_RESOURCES_PHASE = uid("PHASE_APP_RESOURCES")
APP_EMBED_AU_PHASE = uid("PHASE_APP_EMBED_AU")

AU_SOURCES_PHASE = uid("PHASE_AU_SOURCES")
AU_FRAMEWORKS_PHASE = uid("PHASE_AU_FRAMEWORKS")
AU_RESOURCES_PHASE = uid("PHASE_AU_RESOURCES")

TEST_SOURCES_PHASE = uid("PHASE_TEST_SOURCES")
TEST_FRAMEWORKS_PHASE = uid("PHASE_TEST_FRAMEWORKS")

AU_DEP_PROXY_ID = uid("PROXY_AU")
AU_DEP_ID = uid("DEP_AU")
APP_DEP_PROXY_ID = uid("PROXY_APP")
APP_DEP_ID = uid("DEP_APP")

EMBED_AU_BUILDFILE_ID = uid("BUILDFILE_EMBED_AU")

PROJ_CONFIG_LIST = uid("CFGLIST_PROJ")
PROJ_CFG_DEBUG = uid("CFG_PROJ_DEBUG")
PROJ_CFG_RELEASE = uid("CFG_PROJ_RELEASE")

APP_CONFIG_LIST = uid("CFGLIST_APP")
APP_CFG_DEBUG = uid("CFG_APP_DEBUG")
APP_CFG_RELEASE = uid("CFG_APP_RELEASE")

AU_CONFIG_LIST = uid("CFGLIST_AU")
AU_CFG_DEBUG = uid("CFG_AU_DEBUG")
AU_CFG_RELEASE = uid("CFG_AU_RELEASE")

TEST_CONFIG_LIST = uid("CFGLIST_TEST")
TEST_CFG_DEBUG = uid("CFG_TEST_DEBUG")
TEST_CFG_RELEASE = uid("CFG_TEST_RELEASE")


def fref(path: str) -> str:
    return uid("FREF:" + path)


def bfile(target: str, path: str) -> str:
    return uid(f"BFILE:{target}:{path}")


lines = []
w = lines.append

w("// !$*UTF8*$!")
w("{")
w("\tarchiveVersion = 1;")
w("\tclasses = {};")
w("\tobjectVersion = 56;")
w("\tobjects = {")

# PBXBuildFile
w("\n/* Begin PBXBuildFile section */")
for path, _ in SHARED_SOURCES + APP_SOURCES:
    w(f'\t\t{bfile("APP", path)} /* {os.path.basename(path)} in Sources */ = {{isa = PBXBuildFile; fileRef = {fref(path)}; }};')
for path, _ in SHARED_RESOURCES:
    w(f'\t\t{bfile("APP_RES", path)} /* {os.path.basename(path)} in Resources */ = {{isa = PBXBuildFile; fileRef = {fref(path)}; }};')
for path, _ in SHARED_SOURCES:
    w(f'\t\t{bfile("AU", path)} /* {os.path.basename(path)} in Sources */ = {{isa = PBXBuildFile; fileRef = {fref(path)}; }};')
for path, _ in SHARED_RESOURCES:
    w(f'\t\t{bfile("AU_RES", path)} /* {os.path.basename(path)} in Resources */ = {{isa = PBXBuildFile; fileRef = {fref(path)}; }};')
for path, _ in TEST_SOURCES:
    w(f'\t\t{bfile("TEST", path)} /* {os.path.basename(path)} in Sources */ = {{isa = PBXBuildFile; fileRef = {fref(path)}; }};')
w(f'\t\t{EMBED_AU_BUILDFILE_ID} /* DrumSoupAU.appex in Embed App Extensions */ = {{isa = PBXBuildFile; fileRef = {AU_PRODUCT_ID}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};')
w("/* End PBXBuildFile section */")

# PBXContainerItemProxy
w("\n/* Begin PBXContainerItemProxy section */")
w(f"""\t\t{AU_DEP_PROXY_ID} = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {PROJ_ID};
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {AU_TARGET_ID};
\t\t\tremoteInfo = DrumSoupAU;
\t\t}};""")
w(f"""\t\t{APP_DEP_PROXY_ID} = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {PROJ_ID};
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {APP_TARGET_ID};
\t\t\tremoteInfo = DrumSoup;
\t\t}};""")
w("/* End PBXContainerItemProxy section */")

# PBXCopyFilesBuildPhase (Embed App Extensions)
w("\n/* Begin PBXCopyFilesBuildPhase section */")
w(f"""\t\t{APP_EMBED_AU_PHASE} /* Embed App Extensions */ = {{
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 13;
\t\t\tfiles = (
\t\t\t\t{EMBED_AU_BUILDFILE_ID} /* DrumSoupAU.appex in Embed App Extensions */,
\t\t\t);
\t\t\tname = "Embed App Extensions";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
w("/* End PBXCopyFilesBuildPhase section */")

# PBXFileReference
w("\n/* Begin PBXFileReference section */")
for path, ftype in ALL_FILES:
    w(f'\t\t{fref(path)} /* {os.path.basename(path)} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; path = "{path}"; sourceTree = "<group>"; }};')
w(f'\t\t{APP_PRODUCT_ID} /* DrumSoup.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = DrumSoup.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
w(f'\t\t{AU_PRODUCT_ID} /* DrumSoupAU.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = DrumSoupAU.appex; sourceTree = BUILT_PRODUCTS_DIR; }};')
w(f'\t\t{TEST_PRODUCT_ID} /* DrumSoupTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = DrumSoupTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};')
w("/* End PBXFileReference section */")

# PBXFrameworksBuildPhase
w("\n/* Begin PBXFrameworksBuildPhase section */")
for phase_id, label in [(APP_FRAMEWORKS_PHASE, "APP"), (AU_FRAMEWORKS_PHASE, "AU"), (TEST_FRAMEWORKS_PHASE, "TEST")]:
    w(f"""\t\t{phase_id} /* Frameworks ({label}) */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = ();
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
w("/* End PBXFrameworksBuildPhase section */")

# PBXGroup
w("\n/* Begin PBXGroup section */")
children_refs = "\n".join(f'\t\t\t\t{fref(p)} /* {p} */,' for p, _ in ALL_FILES)
w(f"""\t\t{MAIN_GROUP_ID} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{children_refs}
\t\t\t\t{PRODUCTS_GROUP_ID} /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};""")
w(f"""\t\t{PRODUCTS_GROUP_ID} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{APP_PRODUCT_ID} /* DrumSoup.app */,
\t\t\t\t{AU_PRODUCT_ID} /* DrumSoupAU.appex */,
\t\t\t\t{TEST_PRODUCT_ID} /* DrumSoupTests.xctest */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};""")
w("/* End PBXGroup section */")

# PBXNativeTarget
w("\n/* Begin PBXNativeTarget section */")
w(f"""\t\t{APP_TARGET_ID} /* DrumSoup */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {APP_CONFIG_LIST};
\t\t\tbuildPhases = (
\t\t\t\t{APP_SOURCES_PHASE},
\t\t\t\t{APP_FRAMEWORKS_PHASE},
\t\t\t\t{APP_RESOURCES_PHASE},
\t\t\t\t{APP_EMBED_AU_PHASE},
\t\t\t);
\t\t\tbuildRules = ();
\t\t\tdependencies = (
\t\t\t\t{AU_DEP_ID},
\t\t\t);
\t\t\tname = DrumSoup;
\t\t\tproductName = DrumSoup;
\t\t\tproductReference = {APP_PRODUCT_ID};
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};""")

w(f"""\t\t{AU_TARGET_ID} /* DrumSoupAU */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {AU_CONFIG_LIST};
\t\t\tbuildPhases = (
\t\t\t\t{AU_SOURCES_PHASE},
\t\t\t\t{AU_FRAMEWORKS_PHASE},
\t\t\t\t{AU_RESOURCES_PHASE},
\t\t\t);
\t\t\tbuildRules = ();
\t\t\tdependencies = ();
\t\t\tname = DrumSoupAU;
\t\t\tproductName = DrumSoupAU;
\t\t\tproductReference = {AU_PRODUCT_ID};
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};""")

w(f"""\t\t{TEST_TARGET_ID} /* DrumSoupTests */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {TEST_CONFIG_LIST};
\t\t\tbuildPhases = (
\t\t\t\t{TEST_SOURCES_PHASE},
\t\t\t\t{TEST_FRAMEWORKS_PHASE},
\t\t\t);
\t\t\tbuildRules = ();
\t\t\tdependencies = (
\t\t\t\t{APP_DEP_ID},
\t\t\t);
\t\t\tname = DrumSoupTests;
\t\t\tproductName = DrumSoupTests;
\t\t\tproductReference = {TEST_PRODUCT_ID};
\t\t\tproductType = "com.apple.product-type.bundle.unit-test";
\t\t}};""")
w("/* End PBXNativeTarget section */")

# PBXProject
w("\n/* Begin PBXProject section */")
w(f"""\t\t{PROJ_ID} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tLastSwiftUpdateCheck = 1500;
\t\t\t\tLastUpgradeCheck = 1500;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{TEST_TARGET_ID} = {{
\t\t\t\t\t\tTestTargetID = {APP_TARGET_ID};
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {PROJ_CONFIG_LIST};
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = de;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (de, en, Base);
\t\t\tmainGroup = {MAIN_GROUP_ID};
\t\t\tproductRefGroup = {PRODUCTS_GROUP_ID};
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{APP_TARGET_ID},
\t\t\t\t{AU_TARGET_ID},
\t\t\t\t{TEST_TARGET_ID},
\t\t\t);
\t\t}};""")
w("/* End PBXProject section */")

# PBXResourcesBuildPhase
w("\n/* Begin PBXResourcesBuildPhase section */")
app_res_refs = "\n".join(f'\t\t\t\t{bfile("APP_RES", p)},' for p, _ in SHARED_RESOURCES)
au_res_refs = "\n".join(f'\t\t\t\t{bfile("AU_RES", p)},' for p, _ in SHARED_RESOURCES)
w(f"""\t\t{APP_RESOURCES_PHASE} = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{app_res_refs}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
w(f"""\t\t{AU_RESOURCES_PHASE} = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{au_res_refs}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
w("/* End PBXResourcesBuildPhase section */")

# PBXSourcesBuildPhase
w("\n/* Begin PBXSourcesBuildPhase section */")
app_src_refs = "\n".join(f'\t\t\t\t{bfile("APP", p)},' for p, _ in SHARED_SOURCES + APP_SOURCES)
au_src_refs = "\n".join(f'\t\t\t\t{bfile("AU", p)},' for p, _ in SHARED_SOURCES)
test_src_refs = "\n".join(f'\t\t\t\t{bfile("TEST", p)},' for p, _ in TEST_SOURCES)

w(f"""\t\t{APP_SOURCES_PHASE} = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{app_src_refs}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
w(f"""\t\t{AU_SOURCES_PHASE} = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{au_src_refs}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
w(f"""\t\t{TEST_SOURCES_PHASE} = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{test_src_refs}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};""")
w("/* End PBXSourcesBuildPhase section */")

# PBXTargetDependency
w("\n/* Begin PBXTargetDependency section */")
w(f"""\t\t{AU_DEP_ID} = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {AU_TARGET_ID};
\t\t\ttargetProxy = {AU_DEP_PROXY_ID};
\t\t}};""")
w(f"""\t\t{APP_DEP_ID} = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {APP_TARGET_ID};
\t\t\ttargetProxy = {APP_DEP_PROXY_ID};
\t\t}};""")
w("/* End PBXTargetDependency section */")

# XCBuildConfiguration
COMMON_PROJ_SETTINGS = """
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_CXX_LANGUAGE_STANDARD = "gnu++20";
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				CODE_SIGN_IDENTITY = "-";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 6;
				DEVELOPMENT_TEAM = "";
				HEADER_SEARCH_PATHS = (
					"$(inherited)",
					"$(SRCROOT)/Shared",
					"$(SRCROOT)/Shared/DSP",
				);
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				MARKETING_VERSION = 0.3.3;
				SDKROOT = macosx;
				SWIFT_VERSION = 5.0;
"""

w("\n/* Begin XCBuildConfiguration section */")
w(f"""\t\t{PROJ_CFG_DEBUG} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{{COMMON_PROJ_SETTINGS}
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t}};
\t\t\tname = Debug;
\t\t}};""")
w(f"""\t\t{PROJ_CFG_RELEASE} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{{COMMON_PROJ_SETTINGS}
\t\t\t\tENABLE_HARDENED_RUNTIME = YES;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 3;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-O";
\t\t\t}};
\t\t\tname = Release;
\t\t}};""")

for cfg_id, name in [(APP_CFG_DEBUG, "Debug"), (APP_CFG_RELEASE, "Release")]:
    w(f"""\t\t{cfg_id} /* {name} */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tCODE_SIGN_ENTITLEMENTS = "DrumSoupApp/DrumSoupApp.entitlements";
\t\t\t\tCOMBINE_HIDPI_IMAGES = YES;
\t\t\t\tINFOPLIST_FILE = "DrumSoupApp/Info.plist";
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/../Frameworks");
\t\t\t\tOTHER_LDFLAGS = ("$(inherited)", "-framework", "AudioToolbox", "-framework", "AVFoundation", "-framework", "CoreAudioKit", "-framework", "CoreMIDI");
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = "com.drumsoup.app";
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_OBJC_BRIDGING_HEADER = "Shared/DrumSoup-Bridging-Header.h";
\t\t\t}};
\t\t\tname = {name};
\t\t}};""")

for cfg_id, name in [(AU_CFG_DEBUG, "Debug"), (AU_CFG_RELEASE, "Release")]:
    w(f"""\t\t{cfg_id} /* {name} */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tCODE_SIGN_ENTITLEMENTS = "DrumSoupAU/DrumSoupAU.entitlements";
\t\t\t\tINFOPLIST_FILE = "DrumSoupAU/Info.plist";
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/../Frameworks", "@executable_path/../../../../Frameworks");
\t\t\t\tOTHER_LDFLAGS = ("$(inherited)", "-framework", "AudioToolbox", "-framework", "AVFoundation", "-framework", "CoreAudioKit", "-framework", "CoreMIDI");
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = "com.drumsoup.app.DrumSoupAU";
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSWIFT_OBJC_BRIDGING_HEADER = "Shared/DrumSoup-Bridging-Header.h";
\t\t\t}};
\t\t\tname = {name};
\t\t}};""")

for cfg_id, name in [(TEST_CFG_DEBUG, "Debug"), (TEST_CFG_RELEASE, "Release")]:
    w(f"""\t\t{cfg_id} /* {name} */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tBUNDLE_LOADER = "$(TEST_HOST)";
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = "com.drumsoup.app.tests";
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tTEST_HOST = "$(BUILT_PRODUCTS_DIR)/DrumSoup.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/DrumSoup";
\t\t\t}};
\t\t\tname = {name};
\t\t}};""")
w("/* End XCBuildConfiguration section */")

# XCConfigurationList
w("\n/* Begin XCConfigurationList section */")
for cl_id, d_id, r_id, label in [
    (PROJ_CONFIG_LIST, PROJ_CFG_DEBUG, PROJ_CFG_RELEASE, "Project"),
    (APP_CONFIG_LIST, APP_CFG_DEBUG, APP_CFG_RELEASE, "DrumSoup"),
    (AU_CONFIG_LIST, AU_CFG_DEBUG, AU_CFG_RELEASE, "DrumSoupAU"),
    (TEST_CONFIG_LIST, TEST_CFG_DEBUG, TEST_CFG_RELEASE, "DrumSoupTests"),
]:
    w(f"""\t\t{cl_id} /* Build configuration list for {label} */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{d_id} /* Debug */,
\t\t\t\t{r_id} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Debug;
\t\t}};""")
w("/* End XCConfigurationList section */")

w("\t};")
w(f"\trootObject = {PROJ_ID} /* Project object */;")
w("}")

pbxproj_path = os.path.join(PROJ_DIR, "project.pbxproj")
with open(pbxproj_path, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")

# Shared Scheme for DrumSoup (with DrumSoupTests wired in!)
scheme_xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1500"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{APP_TARGET_ID}"
               BuildableName = "DrumSoup.app"
               BlueprintName = "DrumSoup"
               ReferencedContainer = "container:DrumSoup.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{TEST_TARGET_ID}"
               BuildableName = "DrumSoupTests.xctest"
               BlueprintName = "DrumSoupTests"
               ReferencedContainer = "container:DrumSoup.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{APP_TARGET_ID}"
            BuildableName = "DrumSoup.app"
            BlueprintName = "DrumSoup"
            ReferencedContainer = "container:DrumSoup.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{APP_TARGET_ID}"
            BuildableName = "DrumSoup.app"
            BlueprintName = "DrumSoup"
            ReferencedContainer = "container:DrumSoup.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""

with open(os.path.join(SCHEME_DIR, "DrumSoup.xcscheme"), "w", encoding="utf-8") as f:
    f.write(scheme_xml)

print("Generated DrumSoup.xcodeproj successfully!")
