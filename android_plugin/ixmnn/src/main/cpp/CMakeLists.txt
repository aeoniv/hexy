cmake_minimum_required(VERSION 3.22.1)
project(ixmnnjni CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# The default MNN runtime is the existing inference-only release zip. Training
# can only be enabled by switching the entire runtime family to a separately
# qualified build root. Mixing one new MNNTrain .so with these provenance-
# incomplete MNN/Express/llm binaries is forbidden.
set(IXMNN_PACKAGED_MNN_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../../libs/mnn-jni")
set(IXMNN_PINNED_RUNTIME_ROOT "" CACHE PATH "Root containing one qualified MNN runtime family per ABI")
set(IXMNN_PINNED_MNN_REVISION "d407447ed56c4121a11ccbd266dc184ca1ead0c2")

set(IXMNN_MNN_TRAIN_LINKED 0)
if(IXMNN_PINNED_RUNTIME_ROOT)
	set(MNN_LIBS "${IXMNN_PINNED_RUNTIME_ROOT}/${ANDROID_ABI}")
	set(IXMNN_RUNTIME_MANIFEST "${MNN_LIBS}/mnn-runtime-manifest.json")
	if(NOT EXISTS "${IXMNN_RUNTIME_MANIFEST}")
		message(FATAL_ERROR "Qualified runtime family requires ${IXMNN_RUNTIME_MANIFEST}")
	endif()
	file(READ "${IXMNN_RUNTIME_MANIFEST}" IXMNN_RUNTIME_MANIFEST_JSON)
	string(JSON IXMNN_MANIFEST_REVISION ERROR_VARIABLE IXMNN_JSON_ERROR GET "${IXMNN_RUNTIME_MANIFEST_JSON}" mnn_source_revision)
	if(IXMNN_JSON_ERROR OR NOT IXMNN_MANIFEST_REVISION STREQUAL IXMNN_PINNED_MNN_REVISION)
		message(FATAL_ERROR "Runtime manifest must pin MNN revision ${IXMNN_PINNED_MNN_REVISION}: ${IXMNN_JSON_ERROR}")
	endif()
	string(JSON IXMNN_MANIFEST_ABI ERROR_VARIABLE IXMNN_JSON_ERROR GET "${IXMNN_RUNTIME_MANIFEST_JSON}" abi)
	if(IXMNN_JSON_ERROR OR NOT IXMNN_MANIFEST_ABI STREQUAL ANDROID_ABI)
		message(FATAL_ERROR "Runtime manifest ABI must be ${ANDROID_ABI}: ${IXMNN_JSON_ERROR}")
	endif()
	foreach(artifact libMNN.so libMNN_Express.so libMNNTrain.so libMNNTrainUtils.so libllm.so libc++_shared.so)
		if(NOT EXISTS "${MNN_LIBS}/${artifact}")
			message(FATAL_ERROR "Qualified runtime family is missing ${MNN_LIBS}/${artifact}")
		endif()
		string(JSON IXMNN_EXPECTED_SHA ERROR_VARIABLE IXMNN_JSON_ERROR GET "${IXMNN_RUNTIME_MANIFEST_JSON}" artifacts "${artifact}")
		string(LENGTH "${IXMNN_EXPECTED_SHA}" IXMNN_EXPECTED_SHA_LENGTH)
		if(IXMNN_JSON_ERROR OR NOT IXMNN_EXPECTED_SHA_LENGTH EQUAL 64 OR NOT IXMNN_EXPECTED_SHA MATCHES "^[0-9a-fA-F]+$")
			message(FATAL_ERROR "Runtime manifest has no valid SHA-256 for ${artifact}: ${IXMNN_JSON_ERROR}")
		endif()
		file(SHA256 "${MNN_LIBS}/${artifact}" IXMNN_ACTUAL_SHA)
		string(TOLOWER "${IXMNN_EXPECTED_SHA}" IXMNN_EXPECTED_SHA_LOWER)
		if(NOT IXMNN_ACTUAL_SHA STREQUAL IXMNN_EXPECTED_SHA_LOWER)
			message(FATAL_ERROR "Runtime hash mismatch for ${artifact}")
		endif()
	endforeach()
	set(IXMNN_TRAIN_INCLUDE_ROOT "${IXMNN_PINNED_RUNTIME_ROOT}/include/MNNTrain")
	foreach(header optimizer/ParameterOptimizer.hpp transformer/Transformer.hpp)
		if(NOT EXISTS "${IXMNN_TRAIN_INCLUDE_ROOT}/${header}")
			message(FATAL_ERROR "Qualified runtime family is missing pinned training header ${header}")
		endif()
		string(JSON IXMNN_EXPECTED_SHA ERROR_VARIABLE IXMNN_JSON_ERROR GET "${IXMNN_RUNTIME_MANIFEST_JSON}" train_headers "${header}")
		string(LENGTH "${IXMNN_EXPECTED_SHA}" IXMNN_EXPECTED_SHA_LENGTH)
		if(IXMNN_JSON_ERROR OR NOT IXMNN_EXPECTED_SHA_LENGTH EQUAL 64 OR NOT IXMNN_EXPECTED_SHA MATCHES "^[0-9a-fA-F]+$")
			message(FATAL_ERROR "Runtime manifest has no valid SHA-256 for pinned training header ${header}: ${IXMNN_JSON_ERROR}")
		endif()
		file(SHA256 "${IXMNN_TRAIN_INCLUDE_ROOT}/${header}" IXMNN_ACTUAL_SHA)
		string(TOLOWER "${IXMNN_EXPECTED_SHA}" IXMNN_EXPECTED_SHA_LOWER)
		if(NOT IXMNN_ACTUAL_SHA STREQUAL IXMNN_EXPECTED_SHA_LOWER)
			message(FATAL_ERROR "Runtime training header hash mismatch for ${header}")
		endif()
	endforeach()
	set(IXMNN_MNN_TRAIN_LINKED 1)
else()
	set(MNN_LIBS "${IXMNN_PACKAGED_MNN_ROOT}/${ANDROID_ABI}")
endif()

foreach(lib MNN MNN_Express llm)
	add_library(${lib} SHARED IMPORTED)
	set_target_properties(${lib} PROPERTIES IMPORTED_LOCATION "${MNN_LIBS}/lib${lib}.so")
endforeach()

if(IXMNN_MNN_TRAIN_LINKED)
	add_library(MNNTrain SHARED IMPORTED)
	set_target_properties(MNNTrain PROPERTIES IMPORTED_LOCATION "${MNN_LIBS}/libMNNTrain.so")
endif()

# q6/q6.cpp is pure C++17 with no MNN in it, so the same file compiles into
# tests/native/q6_test.cpp on a desktop and is checked against the GDScript.
# ffbrain/ffbrain.cpp is the same deal for N7: a sparse leaky rate network in
# pure C++17, shared with tests/native/ffbrain_test.cpp on the desktop. Its
# contract is BIT-EXACT against tests/golden/ffbrain_fixture.json, so it is
# compiled with fused multiply-add contraction OFF -- a contracted a*b+c on
# arm64 rounds once where the fixture rounds twice, and the golden floats stop
# matching.
set(IXMNN_SOURCES ixmnn_jni.cpp find.cpp q6/q6.cpp ffbrain/ffbrain.cpp)
if(IXMNN_MNN_TRAIN_LINKED)
	list(APPEND IXMNN_SOURCES learning/temporal_trainer.cpp learning/temporal_job.cpp)
endif()
add_library(ixmnnjni SHARED ${IXMNN_SOURCES})
set_source_files_properties(ffbrain/ffbrain.cpp PROPERTIES COMPILE_OPTIONS "-ffp-contract=off")
target_include_directories(ixmnnjni PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_CURRENT_SOURCE_DIR}/include")
if(IXMNN_MNN_TRAIN_LINKED)
	target_include_directories(ixmnnjni BEFORE PRIVATE
		"${IXMNN_PINNED_RUNTIME_ROOT}/include"
		"${IXMNN_PINNED_RUNTIME_ROOT}/include/MNN"
		"${IXMNN_TRAIN_INCLUDE_ROOT}/optimizer"
		"${IXMNN_TRAIN_INCLUDE_ROOT}/transformer"
		"${IXMNN_TRAIN_INCLUDE_ROOT}/nn")
endif()
target_compile_definitions(ixmnnjni PRIVATE IXMNN_MNN_TRAIN_LINKED=${IXMNN_MNN_TRAIN_LINKED})
target_link_libraries(ixmnnjni llm MNN_Express MNN log)
if(IXMNN_MNN_TRAIN_LINKED)
	target_link_libraries(ixmnnjni MNNTrain)
endif()
