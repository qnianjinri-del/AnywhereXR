"""Create the portable visionOS project with a standard shared scheme. Uses the Python stdlib."""
from pathlib import Path
import hashlib, json, os
root=Path(__file__).resolve().parents[1]
def store_file(target,body):
    if not target.exists() or target.read_text()!=body:
        target.write_text(body)
app='Anywhere'
project=root/(app+'.xcodeproj')
project.mkdir(exist_ok=True)
scheme=project/'xcshareddata'/'xcschemes'
scheme.mkdir(parents=True,exist_ok=True)
def uid(s):return hashlib.sha256(('Garden.'+str(s)).encode()).hexdigest()[:24].upper()
records=[]
def plus(key,isa,body):
    records.append(f'\t\t{uid(key)} = {{isa = {isa}; {body} }};')
    return uid(key)
def many(ids):
    return '('+', '.join(ids)+');'
def group(name,contents):
    return plus('group/'+name,'PBXGroup',f'path = {name}; children = {many(contents)} sourceTree = "<group>";')
def ref(path,kind):
    return plus('ref/'+str(path),'PBXFileReference',f'lastKnownFileType = {kind}; path = "{Path(path).name}"; sourceTree = "<group>";')
def entry(file):return plus('entry/'+file,'PBXBuildFile',f'fileRef = {file};')
sources=[];groups=[]
for section in ['Core','App']:
    swift=[ref(str(p.relative_to(root)),'sourcecode.swift') for p in sorted((root/section).glob('*.swift'))]
    groups.append(group(section,swift))
    sources.extend(entry(item) for item in swift)
art=ref('Art','folder')
icon=ref('Emblems.xcassets','folder.assetcatalog')
plist=ref('Info.plist','text.plist.xml')
resources=[entry(art),entry(icon)]
product=plus('product','PBXFileReference','explicitFileType = wrapper.application; includeInIndex = 0; path = Anywhere.app; sourceTree = BUILT_PRODUCTS_DIR;')
products=plus('products','PBXGroup',f'name = Products; children = {many([product])} sourceTree = "<group>";')
main=plus('main','PBXGroup',f'children = {many(groups+[icon,art,plist,products])} sourceTree = "<group>";')
phases=[]
for name,files in [('Sources',sources),('Frameworks',[]),('Resources',resources)]:
    phases.append(plus(name,'PBX'+name+'BuildPhase',f'buildActionMask = 2147483647; files = {many(files)} runOnlyForDeploymentPostprocessing = 0;'))
options=dict(XROS_DEPLOYMENT_TARGET='26.0',SDKROOT='xros',SUPPORTED_PLATFORMS='xros xrsimulator',TARGETED_DEVICE_FAMILY='7',SWIFT_VERSION='6.0',SWIFT_STRICT_CONCURRENCY='complete',CLANG_ENABLE_MODULES='YES',ENABLE_USER_SCRIPT_SANDBOXING='YES',ALWAYS_SEARCH_USER_PATHS='NO')
meta=dict(PRODUCT_NAME=app,PRODUCT_BUNDLE_IDENTIFIER='org.example.AnywhereXR',INFOPLIST_FILE='Info.plist',MARKETING_VERSION='3.0',CURRENT_PROJECT_VERSION='30',CODE_SIGN_STYLE='Automatic',GENERATE_INFOPLIST_FILE='NO',LD_RUNPATH_SEARCH_PATHS='$(inherited) @executable_path/Frameworks',ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon')
def configs(key,opts):
    ids=[]
    for label in ['Debug','Release']:
        settings=opts.copy()
        if key=='project':
            settings.update(SWIFT_OPTIMIZATION_LEVEL='-O',SWIFT_COMPILATION_MODE='wholemodule',DEBUG_INFORMATION_FORMAT='dwarf',ONLY_ACTIVE_ARCH='YES' if label=='Debug' else 'NO')
            if label=='Debug':settings.update(SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG $(inherited)')
        props=' '.join(k+' = '+json.dumps(v)+';' for k,v in settings.items())
        ids.append(plus(key+label,'XCBuildConfiguration',f'buildSettings = {{ {props} }}; name = {label};'))
    return plus(key+'cfg','XCConfigurationList',f'buildConfigurations = {many(ids)} defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
pr= configs('project',options)
tg= configs('target',meta)
target=plus('garden','PBXNativeTarget',f'buildConfigurationList = {tg}; buildPhases = {many(phases)} buildRules = (); dependencies = (); name = Anywhere; productName = Anywhere; productReference = {product}; productType = "com.apple.product-type.application";')
pid=plus('container','PBXProject',f'attributes = {{BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 2700; }}; buildConfigurationList = {pr}; compatibilityVersion = "Xcode 15.0"; developmentRegion = "zh-Hans"; hasScannedForEncodings = 0; knownRegions = (en, Base, "zh-Hans"); mainGroup = {main}; productRefGroup = {products}; projectDirPath = ""; projectRoot = ""; targets = {many([target])}')
store_file(project/'project.pbxproj','// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 60;\n\tobjects = {\n'+'\n'.join(records)+'\n\t};\n\trootObject = '+pid+';\n}\n')
item=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="{app}.app" BlueprintName="{app}" ReferencedContainer="container:{app}.xcodeproj"/>'
store_file(scheme/(app+'.xcscheme'),f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{item}</BuildActionEntry></BuildActionEntries>
  </BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables/></TestAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="NO">
    <BuildableProductRunnable runnableDebuggingMode="0">{item}</BuildableProductRunnable>
  </LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{item}</BuildableProductRunnable></ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
