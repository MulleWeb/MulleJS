//
// Copyright (c) 2020 Nat!, Mulle kybernetiK
//
#import "import.h"

#define MULLE_JS_VERSION	((0 << 20) | (1 << 8) | 3)

#define MULLEJS_TAG   "MulleJS"


@interface MulleJS : NSObject
{
	void                 *_state;
   NSMutableDictionary  *_objectTable;
}

+ (BOOL) isStrict;

- (BOOL) runScriptUTF8String:(char *) s;
- (BOOL) runScriptFileUTF8String:(char *) filename;

@end


@interface MulleJS( Forwarding) < NSMutableDictionary>
@end


#ifdef __has_include
# if __has_include( "_MulleJS-versioncheck.h")
#  include "_MulleJS-versioncheck.h"
# endif
#endif

