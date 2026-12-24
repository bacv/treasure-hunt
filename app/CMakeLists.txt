cmake_minimum_required(VERSION 3.14)
project(GlassworksPlugin LANGUAGES CXX)

include($ENV{LOGOS_MODULE_BUILDER_ROOT}/cmake/LogosModule.cmake)
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/metadata.json" METADATA_JSON)
string(JSON MODULE_NAME GET ${METADATA_JSON} name)

logos_module(
    NAME ${MODULE_NAME}
    REP_FILE src/glassworks.rep
    SOURCES
        src/glassworks_backend.h
        src/glassworks_backend.cpp
    INCLUDE_DIRS
        src
)
