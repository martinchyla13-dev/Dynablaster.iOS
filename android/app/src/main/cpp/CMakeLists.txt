cmake_minimum_required(VERSION 3.22)
project(dyna LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 17)

get_filename_component(REPO "${CMAKE_CURRENT_LIST_DIR}/../../../../.." ABSOLUTE)
set(DOSBOX "${REPO}/dosbox")
# Reuse the exact source list from this DOSBox fork, with the mobile backend below.
file(READ "${DOSBOX}/Makefile" DOSBOX_MAKEFILE)
string(REGEX MATCH "DOSBOX_SRC=[^=]*GUI_SRC" DOSBOX_LIST "${DOSBOX_MAKEFILE}")
string(REGEX MATCHALL "\\./src/[^ \t\n]+\\.cpp" DOSBOX_SOURCES "${DOSBOX_LIST}")
list(FILTER DOSBOX_SOURCES EXCLUDE REGEX "/(gui_tk|ipx|ipxserver|softmodem|nullmodem|shell|programs|drive_virtual|mixer|keyboard|pic)\\.cpp$")
list(TRANSFORM DOSBOX_SOURCES PREPEND "${DOSBOX}/")
add_library(dyna SHARED
    bridge.cpp platform.cpp dos_pic.cpp dos_mixer.cpp dos_keyboard.cpp dos_shell.cpp dos_programs.cpp dos_virtual_drive.cpp
    ${DOSBOX_SOURCES}
    "${DOSBOX}/src/dos/drive_overlay.cpp"
    "${DOSBOX}/src/hardware/mame/fmopl.cpp"
    "${DOSBOX}/src/hardware/mame/saa1099.cpp"
    "${DOSBOX}/src/hardware/mame/sn76496.cpp"
    "${DOSBOX}/src/hardware/mame/ymdeltat.cpp"
    "${DOSBOX}/src/hardware/mame/ymf262.cpp"
    "${DOSBOX}/src/gui/midi.cpp"
    "${DOSBOX}/src/gui/render.cpp"
    "${DOSBOX}/src/gui/render_scalers.cpp")
target_include_directories(dyna PRIVATE
    "${CMAKE_CURRENT_LIST_DIR}" "${DOSBOX}/include"
    "${REPO}/SDL/include" "${REPO}/dospad/Main")
target_compile_definitions(dyna PRIVATE HAVE_CONFIG_H=1)
target_compile_options(dyna PRIVATE -Wno-register)
target_link_libraries(dyna PRIVATE aaudio log z)
target_link_options(dyna PRIVATE "-Wl,-z,max-page-size=16384" "-Wl,--no-undefined")
# The bundled SDL 1.3 headers omit CD types. Reuse the fork's compatibility declarations.
file(READ "${DOSBOX}/src/dos/cdrom.h" CDROM_HEADER)
string(FIND "${CDROM_HEADER}" "/***** BEGIN COPY" CD_START)
string(FIND "${CDROM_HEADER}" "/***** END COPY" CD_END)
math(EXPR CD_LENGTH "${CD_END} - ${CD_START}")
string(SUBSTRING "${CDROM_HEADER}" ${CD_START} ${CD_LENGTH} CD_TYPES)
configure_file(sdl_compat.h.in sdl_compat.h @ONLY)
target_compile_options(dyna PRIVATE -include "${CMAKE_CURRENT_BINARY_DIR}/sdl_compat.h")
