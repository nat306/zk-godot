
# ZKG-80: macOS-Frameworks fuer die Mac-Quellen aus rts/System (sonst nur im Ziel legacy gelinkt).
if (APPLE)
	target_link_libraries(engine-headless
		"-framework Foundation" "-framework CoreFoundation" "-framework CoreGraphics" "-framework AppKit" objc)
endif ()
