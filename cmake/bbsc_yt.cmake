# BBSC: Yharnam Together on bbhost. The seamless co-op (emulator/src/core/bloodborne_*.cpp) and the
# PS4 network and PSN libraries with the shadNet client, compiled as BBport compiles them
# (bbport/gpu/CMakeLists.txt): those sources unchanged, BBport's shim headers first.
set(BB_YT_ROOT "D:/BBSC/review/yharnam-collab-test" CACHE PATH "The Yharnam Together source")
set(BB_YT_GPU ${BB_YT_ROOT}/bbport/gpu)
set(BB_EMULATOR_SRC ${BB_YT_ROOT}/emulator/src)
set(BB_SERVER_SRC ${BB_YT_ROOT}/server)
# A release (as BBport's BB_PRODUCTION): no cheats, save editor, debug menu or camera, or autoplay.
option(BB_PRODUCTION "Release build: no cheats, save editor, debug tools or autoplay" OFF)
if(BB_PRODUCTION)
    set(BB_YT_PRODUCTION 1)
else()
    set(BB_YT_PRODUCTION 0)
endif()

# The upstream bbhost this fork is merged onto (update it with each merge): written beside bbhost.exe as
# engine-version.txt, which the package puts in bin\ for the launcher's update choices (bbport_coop.py
# installed_engine: "bbhost 0.2.27").
set(BBSC_ENGINE_VERSION "0.2.27")
file(WRITE "${CMAKE_BINARY_DIR}/engine-version.txt" "bbhost ${BBSC_ENGINE_VERSION}\n")

find_package(fmt REQUIRED)
find_package(Boost REQUIRED)
find_package(Zydis REQUIRED)
find_package(nlohmann_json CONFIG REQUIRED)
find_package(Protobuf CONFIG QUIET)
if(NOT Protobuf_FOUND)
    find_package(Protobuf REQUIRED)
endif()
find_package(OpenSSL REQUIRED)

set(SHADNET_PROTO_OUT "${CMAKE_BINARY_DIR}/shadnet_proto_gen")
file(MAKE_DIRECTORY "${SHADNET_PROTO_OUT}")
add_custom_command(
    OUTPUT "${SHADNET_PROTO_OUT}/shadnet.pb.cc" "${SHADNET_PROTO_OUT}/shadnet.pb.h"
    COMMAND protobuf::protoc "--proto_path=${BB_SERVER_SRC}/src"
            "--cpp_out=${SHADNET_PROTO_OUT}" "${BB_SERVER_SRC}/src/shadnet.proto"
    DEPENDS "${BB_SERVER_SRC}/src/shadnet.proto")
add_custom_command(
    OUTPUT "${SHADNET_PROTO_OUT}/coop.pb.cc" "${SHADNET_PROTO_OUT}/coop.pb.h"
    COMMAND protobuf::protoc "--proto_path=${BB_SERVER_SRC}/coop"
            "--cpp_out=${SHADNET_PROTO_OUT}" "${BB_SERVER_SRC}/coop/coop.proto"
    DEPENDS "${BB_SERVER_SRC}/coop/coop.proto")

file(GLOB_RECURSE BBNET_SOURCES CONFIGURE_DEPENDS ${BB_EMULATOR_SRC}/core/libraries/network/*.cpp
    ${BB_EMULATOR_SRC}/core/libraries/np/*.cpp ${BB_EMULATOR_SRC}/shadnet/*.cpp)
list(FILTER BBNET_SOURCES EXCLUDE REGEX
    "np_trophy|trophy_ui|np_sns_facebook_dialog|np_profile_dialog/|np_commerce/")
file(GLOB BBCOOP_SOURCES CONFIGURE_DEPENDS ${BB_YT_GPU}/bbcoop/*.cpp)
foreach(name re party patches join travel flags_store kills_hp party_rules party_death portrait altar
        compass pings host_rules boss_tempo host_rules_game pings_game duel duel_game spectate camera
        map map_screen boards world_log server_world team invasion trade autoplay trace_diag re_tracer
        crash_dump write_watch)
  list(APPEND BBCOOP_SOURCES ${BB_EMULATOR_SRC}/core/bloodborne_${name}.cpp)
endforeach()
list(APPEND BBCOOP_SOURCES ${BB_SERVER_SRC}/coop/world_log.cpp ${BB_SERVER_SRC}/coop/coop_messages.cpp
    ${BB_SERVER_SRC}/coop/trade.cpp ${BB_SERVER_SRC}/coop/link_crypto.cpp ${BB_SERVER_SRC}/coop/duel.cpp
    ${BB_EMULATOR_SRC}/core/guest_hook.cpp ${BB_EMULATOR_SRC}/core/file_format/psf.cpp)

add_custom_target(bbcoop_revision
    COMMAND ${CMAKE_COMMAND} -DOUT=${CMAKE_BINARY_DIR}/yt-include/bbcoop_revision.h
            -DSOURCE=${BB_YT_GPU} -P ${BB_YT_GPU}/bbcoop/revision.cmake
    BYPRODUCTS ${CMAKE_BINARY_DIR}/yt-include/bbcoop_revision.h)

set(BBNET_EXTRA_SOURCES)
if(WIN32)
    list(APPEND BBNET_EXTRA_SOURCES ${BB_YT_GPU}/third_party/wepoll/wepoll.c)
endif()
add_library(bbnet STATIC ${BBNET_SOURCES} "${SHADNET_PROTO_OUT}/shadnet.pb.cc"
    "${SHADNET_PROTO_OUT}/coop.pb.cc" ${BB_YT_GPU}/bbnet/bbnet_glue.cpp ${BBCOOP_SOURCES}
    ${BBNET_EXTRA_SOURCES} ${BB_YT_GPU}/shim/common/assert.cpp
    ${BB_YT_GPU}/shim/common/logging/log.cpp ${BB_YT_GPU}/shadps4/common/decoder.cpp
    ${BB_YT_GPU}/shadps4/common/io_file.cpp ${BB_YT_GPU}/shadps4/common/path_util.cpp
    ${BB_YT_GPU}/shadps4/common/thread.cpp ${BB_YT_GPU}/shadps4/common/error.cpp
    ${BB_YT_GPU}/shadps4/common/string_util.cpp)
add_dependencies(bbnet bbcoop_revision)
target_compile_features(bbnet PUBLIC cxx_std_23)
target_include_directories(bbnet PRIVATE ${BB_YT_GPU}/shim ${BB_YT_GPU}/shadps4 ${BB_YT_GPU}
    "${SHADNET_PROTO_OUT}" ${CMAKE_BINARY_DIR}/yt-include ${BB_YT_GPU}/third_party/imgui
    ${BB_YT_GPU}/third_party/httplib ${BB_YT_GPU}/third_party/xbyak
    ${BB_YT_GPU}/third_party/magic_enum/include ${BB_YT_GPU}/third_party/magic_enum/include/magic_enum
    ${BB_EMULATOR_SRC} ${BB_SERVER_SRC})
if(WIN32)
    target_include_directories(bbnet PRIVATE ${BB_YT_GPU}/third_party/wepoll)
endif()
target_compile_definitions(bbnet PRIVATE BBSC_ON_BBHOST BLOODBORNE_PARTY_DEATH_ALWAYS=1 BLOODBORNE_PARTY_HUD=1
    BLOODBORNE_NATIVE_PORT=1 CPPHTTPLIB_OPENSSL_SUPPORT CPPHTTPLIB_ZLIB_SUPPORT BOOST_ASIO_STANDALONE
    NDEBUG)
target_compile_definitions(bbnet PUBLIC BB_PRODUCTION=${BB_YT_PRODUCTION})
target_compile_options(bbnet PRIVATE -mno-red-zone -Wno-deprecated-declarations
    -Wno-missing-field-initializers)
if(WIN32)
    target_compile_definitions(bbnet PUBLIC NOMINMAX WIN32_LEAN_AND_MEAN WIN32)
    target_compile_options(bbnet PRIVATE
        $<$<COMPILE_LANGUAGE:CXX>:-include ${BB_YT_GPU}/shim/bb_win_compat.h>)
endif()
target_link_libraries(bbnet PRIVATE nlohmann_json::nlohmann_json OpenSSL::SSL OpenSSL::Crypto ZLIB::ZLIB)
target_link_libraries(bbnet PUBLIC Vulkan::Headers fmt::fmt Boost::headers protobuf::libprotobuf
    Zydis::Zydis)
if(WIN32)
    target_link_libraries(bbnet PUBLIC ws2_32 iphlpapi bcrypt crypt32 dbghelp)
endif()

target_sources(bbhost PRIVATE src/yt/yt_host.cpp)
target_include_directories(bbhost PRIVATE ${BB_YT_GPU})
target_link_libraries(bbhost PRIVATE bbnet)
if(WIN32)
    target_link_options(bbhost PRIVATE -Wl,--error-limit=0)
    target_link_libraries(bbhost PRIVATE ntdll onecore)
endif()

# The team screen, the map, the HUD panels and the System menu's pages: BBport's overlay, on bbhost's
# Dear ImGui (the same version), with src/yt/shim standing in for its renderer's headers.
set(BB_YT_SHIM ${BB_YT_GPU}/shim)
add_library(ytui STATIC ${BB_YT_SHIM}/bbport_overlay.cpp ${BB_YT_SHIM}/bbport_map_3d.cpp ${BB_YT_SHIM}/bbport_game_art.cpp
    ${BB_YT_SHIM}/bbport_prompts.cpp ${BB_YT_SHIM}/bbport_coop_art.cpp ${BB_YT_SHIM}/bbport_party_icons.cpp
    ${BB_YT_SHIM}/bbport_map_art.cpp ${BB_YT_SHIM}/bbport_map_charts.cpp ${BB_YT_SHIM}/bbport_map_collision.cpp
    ${BB_YT_SHIM}/bbport_save_editor.cpp ${BB_YT_SHIM}/bbport_save_editor_items.cpp
    ${BB_YT_SHIM}/bbport_trade_menu.cpp ${BB_YT_SHIM}/bbport_trade_rows.cpp ${BB_YT_SHIM}/bbport_game_menu.cpp
    ${BB_YT_SHIM}/bbport_portraits.cpp ${BB_YT_SHIM}/bbport_settings.cpp ${BB_YT_SHIM}/bbport_pad_rebind.cpp
    ${BB_YT_GPU}/third_party/miniz/miniz.c ${BB_YT_GPU}/third_party/miniz/miniz_tdef.c
    ${BB_YT_GPU}/third_party/miniz/miniz_tinfl.c ${BB_YT_GPU}/third_party/miniz/miniz_zip.c)
target_compile_features(ytui PUBLIC cxx_std_23)
file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/yt-include")
if(NOT EXISTS "${CMAKE_BINARY_DIR}/yt-include/miniz_export.h")
    file(WRITE "${CMAKE_BINARY_DIR}/yt-include/miniz_export.h" "#pragma once\n#define MINIZ_EXPORT\n")
endif()
# Generate map_3d_vert.h and map_3d_frag.h standalone (no prior bbport build required).
set(YT_SHADER_DIR "${CMAKE_BINARY_DIR}/yt-include/video_core/host_shaders")
find_program(YT_GLSLANG NAMES glslangValidator glslang)
set(YT_SHADER_HEADERS)
if(YT_GLSLANG AND EXISTS "${BB_YT_SHIM}/shaders/map_3d.vert")
    foreach(pair "map_3d.vert:map_3d_vert" "map_3d.frag:map_3d_frag")
        string(REPLACE ":" ";" pair_list "${pair}")
        list(GET pair_list 0 s_file)
        list(GET pair_list 1 s_name)
        string(TOUPPER "${s_name}" s_sym)
        set(s_out "${YT_SHADER_DIR}/${s_name}.h")
        add_custom_command(OUTPUT "${s_out}"
            COMMAND ${CMAKE_COMMAND} -E make_directory "${YT_SHADER_DIR}"
            COMMAND "${YT_GLSLANG}" --target-env vulkan1.3 -o "${s_out}" --vn "${s_sym}" "${BB_YT_SHIM}/shaders/${s_file}"
            COMMAND ${CMAKE_COMMAND} "-DHEADER_FILE=${s_out}" -P "${BB_YT_GPU}/shadps4/video_core/host_shaders/AddShaderHeaderInclude.cmake"
            DEPENDS "${BB_YT_SHIM}/shaders/${s_file}" VERBATIM)
        list(APPEND YT_SHADER_HEADERS "${s_out}")
    endforeach()
    add_custom_target(yt_map_shaders DEPENDS ${YT_SHADER_HEADERS})
    add_dependencies(ytui yt_map_shaders)
endif()
target_include_directories(ytui PRIVATE ${CMAKE_SOURCE_DIR}/src/yt/shim ${BB_YT_SHIM} ${BB_YT_GPU}/shadps4
    ${BB_YT_GPU} ${CMAKE_SOURCE_DIR}/third_party/imgui ${CMAKE_SOURCE_DIR}/third_party/imgui/backends
    ${CMAKE_BINARY_DIR}/yt-include ${BB_YT_GPU}/third_party/miniz ${BB_YT_GPU}/third_party/magic_enum/include
    ${BB_YT_GPU}/third_party/magic_enum/include/magic_enum ${BB_YT_GPU}/third_party/half/include
    ${BB_YT_ROOT}/bbport/out/gpu/include ${BB_YT_ROOT}/bbport/out/gpu/third_party/miniz ${BB_EMULATOR_SRC})
target_compile_definitions(ytui PRIVATE BB_PRODUCTION=${BB_YT_PRODUCTION} BBSC_ON_BBHOST NDEBUG BLOODBORNE_NATIVE_PORT=1
    BB_FONT_PATH="${BB_YT_GPU}/third_party/fonts/DejaVuSans.ttf"
    BB_SERIF_FONT_PATH="${BB_YT_GPU}/third_party/fonts/DejaVuSerif.ttf"
    BB_PARTY_ICONS_PATH="${BB_YT_GPU}/art/party_icons.bin"
    BB_COOP_ART_PATH="${BB_YT_GPU}/art/coop_art.bin")
target_compile_options(ytui PRIVATE -mno-red-zone -Wno-deprecated-declarations -Wno-missing-field-initializers)
if(WIN32)
    target_compile_definitions(ytui PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN WIN32)
    target_compile_options(ytui PRIVATE
        $<$<COMPILE_LANGUAGE:CXX>:-include ${BB_YT_GPU}/shim/bb_win_compat.h>)
endif()
target_link_libraries(ytui PUBLIC Vulkan::Headers fmt::fmt SDL3::SDL3 nlohmann_json::nlohmann_json)
target_link_libraries(bbhost PRIVATE ytui)
target_link_libraries(ytui PUBLIC bbnet)

target_sources(ytui PRIVATE src/yt/yt_ui.cpp src/yt/yt_gpu.cpp)
if(WIN32)
    target_link_libraries(ytui PUBLIC xxhash)
else()
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(YT_XXHASH REQUIRED IMPORTED_TARGET libxxhash)
    target_link_libraries(ytui PUBLIC PkgConfig::YT_XXHASH)
endif()
target_include_directories(ytui PRIVATE ${CMAKE_SOURCE_DIR}/src)
target_compile_definitions(ytui PRIVATE VK_NO_PROTOTYPES)
find_package(VulkanMemoryAllocator CONFIG QUIET)
if(TARGET GPUOpen::VulkanMemoryAllocator)
    target_link_libraries(ytui PRIVATE GPUOpen::VulkanMemoryAllocator)
elseif(WIN32)
    target_include_directories(ytui PRIVATE C:/msys64/clang64/include/vma)
endif()
