cmake_minimum_required(VERSION 3.16)

project(Tangens VERSION 0.1 LANGUAGES CXX OBJCXX)

set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Quick Multimedia PdfQuick WebEngineQuick Network ShaderTools)

qt_standard_project_setup(REQUIRES 6.10)

qt_add_executable(appTangens
    main.cpp
)

# The lens's glass (LensItem.qml), the glow under each component (ComponentFrame.qml), the veil over everything behind the
# lens (Main.qml) and the mark on the components you're on in it (Workspace.qml), compiled with every build into .qsb
# files that run on Metal (and Qt's other graphics backends), bundled into the app at qrc:/shaders/lens.frag.qsb and so
# on. Each qt_add_shaders needs a name of its own: two with the same name clash.
qt_add_shaders(appTangens "shaders"
    PREFIX "/"
    FILES
        shaders/lens.frag
        shaders/glow.frag
        shaders/veil.frag
        shaders/mark.frag
)

# The one web profile all web pages share (WebProfile.qml)
set_source_files_properties(WebProfile.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
# How big components are when maximized (MaximizedSize.qml)
set_source_files_properties(MaximizedSize.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
# The colours an expanded tab bar can have (ComponentColors.qml)
set_source_files_properties(ComponentColors.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

# The QML files, bundled into the app under the name "Tangens"
qt_add_qml_module(appTangens
    URI Tangens
    QML_FILES
        Main.qml
        Workspace.qml
        ComponentFrame.qml
        TextFieldItem.qml
        AskPopupItem.qml
        ImageItem.qml
        VideoItem.qml
        PDFItem.qml
        WebViewItem.qml
        PermissionPrompt.qml
        ScreenSharePicker.qml
        EmptySpacePromptItem.qml
        SearchBarItem.qml
        ButtonsMenuItem.qml
        DropZoneItem.qml
        GridItem.qml
        OverlayView.qml
        MaximizedViewItem.qml
        ComponentSnapshotItem.qml
        CopyItem.qml
        WebProfile.qml
        MaximizedSize.qml
        ComponentColors.qml
        ComponentIcon.qml
        AppSnapshotItem.qml
        TopMostViewItem.qml
        GlassButton.qml
        CloseIcon.qml
        MaximizeIcon.qml
        PipIcon.qml
        PictureInPictureItem.qml
        StandInItem.qml
        UndoIcon.qml
        GlassContent.qml
        GlassTool.qml
        SnappingTool.qml
        SnapManager.qml
        LiftTimeline.qml
        LiftKeyframes.js
        ExpandedNavigationContainerItem.qml
        LensItem.qml
        LensMath.js
    SOURCES
        WorkspaceModel.h
        WorkspaceModel.cpp
        SaveManager.h
        SaveManager.cpp
        UndoHistory.h
        UndoHistory.cpp
        TextFormatter.h
        TextFormatter.cpp
        NoteImages.h
        NoteImages.cpp
        AppWindows.h
        AppWindows.mm
        LiveWindow.h
        LiveWindow.mm
        WindowBehind.h
        WindowBehind.mm
        WebNotifications.h
        WebNotifications.mm
        AIClient.h
        AIClient.cpp
        GlassToolFile.h
        GlassToolFile.cpp
        MousePosition.h
        ScrollKeeper.h
        PressGuard.h
        ContentColor.h
)

# The glass orb of GlassButton.qml, compiled to qrc:/GlassOrb.frag.qsb. Named apart from the shaders above:
# with the same name, the app kept an old copy of it after it changed.
qt_add_shaders(appTangens "glass_orb_shaders"
    PREFIX "/"
    FILES GlassOrb.frag
)

# The source folder, where the glass tool (GlassTool.qml) saves its settings
target_compile_definitions(appTangens PRIVATE
    SOURCE_FOLDER="${CMAKE_CURRENT_SOURCE_DIR}")

# AppWindows.mm lists the open apps and moves their windows, LiveWindow.mm shows one live, WindowBehind.mm lets one
# be used through Tangens, WebNotifications.mm shows web pages' notifications
set_source_files_properties(AppWindows.mm LiveWindow.mm WindowBehind.mm WebNotifications.mm PROPERTIES COMPILE_OPTIONS -fobjc-arc)

# Info.plist.in is Qt's own, plus why Tangens uses the camera, microphone and location
set_target_properties(appTangens PROPERTIES
    MACOSX_BUNDLE TRUE
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in"
    WIN32_EXECUTABLE TRUE
)

target_link_libraries(appTangens
    PRIVATE Qt6::Quick Qt6::Multimedia Qt6::PdfQuick Qt6::WebEngineQuick
    "-framework AppKit" "-framework ApplicationServices" "-framework ScreenCaptureKit"
    "-framework CoreMedia" "-framework CoreVideo" "-framework Metal"
    "-framework UserNotifications"
)

# Signs the app after every build with the same certificate (an "Apple Development" one, from Xcode), so macOS sees
# every build as the same app and keeps its Screen Recording and Accessibility permissions. Without it, each build has
# a different fingerprint and macOS asks again. Changing it means allowing the permissions once more.
# Each developer uses their own: set TANGENS_SIGN_IDENTITY (in the build's CMake settings, or as an environment
# variable) to its full name or its hash from `security find-identity -v -p codesigning`. Left empty, the first
# "Apple Development" one on this Mac is used, and with none, the app isn't signed.
set(TANGENS_SIGN_IDENTITY "$ENV{TANGENS_SIGN_IDENTITY}" CACHE STRING "Certificate the app is signed with after each build")
set(sign_identity "${TANGENS_SIGN_IDENTITY}")
if(sign_identity STREQUAL "")
    execute_process(COMMAND security find-identity -v -p codesigning OUTPUT_VARIABLE identities ERROR_QUIET)
    string(REGEX MATCH "\"(Apple Development: [^\"]+)\"" found "${identities}")
    set(sign_identity "${CMAKE_MATCH_1}")
endif()
if(sign_identity STREQUAL "")
    message(WARNING "No Apple Development certificate found: the app isn't signed, so macOS will ask for its permissions after each build")
else()
    add_custom_command(TARGET appTangens POST_BUILD
        COMMAND codesign --force --sign "${sign_identity}" "$<TARGET_BUNDLE_DIR:appTangens>"
        COMMENT "Signing appTangens.app with ${sign_identity}"
        VERBATIM
    )
endif()
