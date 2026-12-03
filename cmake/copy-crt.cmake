# Copies the app-local Visual C++ runtime DLLs (cmake -DSRC=<CRT folder> -DDST=<app folder> -P copy-crt.cmake).
file(GLOB _dlls "${SRC}/vcruntime140*.dll" "${SRC}/msvcp140*.dll" "${SRC}/concrt140.dll")
if(NOT _dlls)
  message(FATAL_ERROR "No Visual C++ runtime DLLs in ${SRC}")
endif()
foreach(d IN LISTS _dlls)
  file(COPY "${d}" DESTINATION "${DST}")
endforeach()
