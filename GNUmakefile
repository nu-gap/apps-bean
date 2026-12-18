# Build with GNUstep Make (source GNUstep.sh first if it is not on PATH).
ifeq ($(strip $(GNUSTEP_MAKEFILES)),)
GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(strip $(GNUSTEP_MAKEFILES)),)
$(error GNUstep Make was not found. Install gnustep-make and source GNUstep.sh)
endif

include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = Bean
Bean_OBJC_FILES = $(addprefix Sources/, \
    BeanAuthoring.m BeanPageDecorations.m BeanWordExport.m \
    BeanTableLayout.m BeanWordImport.m BeanSafety.m main.m MyDocument.m PageView.m JHScrollView.m \
    InspectorController.m PrefWindowController.m JHLayoutManager.m \
    KBWordCountingTextStorage.m ServicesObject.m Controller.m \
    EncodeRTFwithPictures.m NSCursorExtensions.m JHScroller.m \
    JHDocumentController.m)

Bean_RESOURCE_FILES_DIR = Resources
Bean_RESOURCE_FILES = defaults.plist icn-beanapp.png \
    $(notdir $(wildcard Resources/*.icns Resources/*.tif)) \
    $(filter-out TBUndoItemImage original.tiff,$(notdir $(wildcard Resources/*.tiff)))
# Copy the complete localization directory, preserving nib directories and help.
Bean_LANGUAGES = English
Bean_LOCALIZED_RESOURCE_FILES = MainMenu.nib MyDocument.nib MarginSheet.nib \
    LinkSheet.nib Inspector.nib Localizable.strings InfoPlist.strings \
    ServicesMenu.strings Credits.rtf
Bean_MAIN_MODEL_FILE = MainMenu.nib
# Use the full-color artwork without ICNS representation selection.
Bean_APPLICATION_ICON = icn-beanapp.png
# BeanInfo.plist is the GNUstep format list; Resources/Info.plist is the Cocoa
# project input. Keep shared application metadata in both files consistent.

# Word import links small parsers directly; no LibreOffice or subprocess is used.
ifeq ($(shell pkg-config --exists wv-1.0 libarchive libxml-2.0 && echo yes),)
$(error Word import requires libwv-dev, libarchive-dev and libxml2-dev)
endif
Bean_OBJCFLAGS += $(shell pkg-config --cflags wv-1.0 libarchive libxml-2.0)
Bean_GUI_LIBS += $(shell pkg-config --libs wv-1.0 libarchive libxml-2.0)

include $(GNUSTEP_MAKEFILES)/application.make

after-all::
	mkdir -p "$(GNUSTEP_BUILD_DIR)/Bean.app/Resources/English.lproj/Bean Help"
	cp -R "$(Bean_RESOURCE_FILES_DIR)/English.lproj/Bean Help/." "$(GNUSTEP_BUILD_DIR)/Bean.app/Resources/English.lproj/Bean Help/"
