# cmake/SourceRecord.cmake -- the commit the library is built from and whether its tree has uncommitted edits.
#
#   cmake -DSOURCE_DIR=<dir> -DGIT=<git, or empty> -DINC=<file> -DRECORD=<file> -P cmake/SourceRecord.cmake
#
# Run at the configure and again at every build (the target mlxf_source_record), because a parent's build
# refreshes the library from a source that moves (a clone that follows a branch, a developer's checkout) without
# configuring it again. It writes
#   INC     one Fortran constant, BUILD_INFO_SOURCE, which mlxf_build_description() reports;
#   RECORD  mlxf_SOURCE_COMMIT and mlxf_SOURCE_DIRTY for the installed package (mlxfConfig.cmake includes it),
# each only when its text changes, so that a build of an unchanged source compiles and installs nothing.
# The commit is the full hash of HEAD when SOURCE_DIR is the top directory of a git checkout; the tree counts as
# edited when git status lists anything (a modified, deleted or added file, or one git neither tracks nor
# ignores, since the build globs its sources). An extracted archive, a directory inside another repository, a
# checkout git refuses to read and a machine without git have no commit: the record says so and never fails.
# git is asked without optional locks: the source directory is not written to.
foreach(_arg SOURCE_DIR INC RECORD)
    if(NOT ${_arg})
        message(FATAL_ERROR "SourceRecord.cmake: -D${_arg}= is missing")
    endif()
endforeach()

set(_commit "")
set(_dirty "")
if(GIT)
    execute_process(COMMAND "${GIT}" --no-optional-locks -C "${SOURCE_DIR}" rev-parse --show-toplevel
        OUTPUT_VARIABLE _top RESULT_VARIABLE _status OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
    if(_status EQUAL 0 AND _top AND IS_DIRECTORY "${_top}")
        file(REAL_PATH "${_top}" _top)
        file(REAL_PATH "${SOURCE_DIR}" _source)
        if(_top STREQUAL _source)
            execute_process(COMMAND "${GIT}" --no-optional-locks -C "${SOURCE_DIR}" rev-parse --verify HEAD
                OUTPUT_VARIABLE _head RESULT_VARIABLE _status OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
            if(_status EQUAL 0 AND _head MATCHES "^[0-9a-f]+$")
                string(LENGTH "${_head}" _length)
                execute_process(COMMAND "${GIT}" --no-optional-locks -C "${SOURCE_DIR}" status --porcelain
                    OUTPUT_VARIABLE _changes RESULT_VARIABLE _status ERROR_QUIET)
                if(_status EQUAL 0 AND _length GREATER_EQUAL 40)
                    set(_commit "${_head}")
                    set(_dirty FALSE)
                    if(NOT _changes STREQUAL "")
                        set(_dirty TRUE)
                    endif()
                endif()
            endif()
        endif()
    endif()
endif()

if(_commit)
    string(SUBSTRING "${_commit}" 0 12 _short)
    set(_text "commit ${_short}")
    if(_dirty)
        string(APPEND _text " with uncommitted edits")
    endif()
else()
    set(_text "no commit recorded")
endif()

# write_if_changed FILE TEXT: FILE holds TEXT; an unchanged file keeps its time
function(write_if_changed file text)
    set(_had "")
    if(EXISTS "${file}")
        file(READ "${file}" _had)
    endif()
    if(NOT _had STREQUAL text)
        file(WRITE "${file}" "${text}")
    endif()
endfunction()
write_if_changed("${INC}" "character(len=*), parameter :: BUILD_INFO_SOURCE = \"${_text}\"\n")
write_if_changed("${RECORD}"
    "# the source this library was built from, written at its build (cmake/SourceRecord.cmake)\nset(mlxf_SOURCE_COMMIT \"${_commit}\")\nset(mlxf_SOURCE_DIRTY \"${_dirty}\")\n")
