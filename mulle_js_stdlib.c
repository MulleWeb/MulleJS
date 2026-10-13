//
//  mulle_js_stdlib.c
//  MulleJS
//
//  Generates MulleJS's own mquickjs standard library.
//
//      cc -I<fork> -o mulle_js_stdlib mulle_js_stdlib.c mquickjs_build.c
//      ./mulle_js_stdlib -a > mquickjs_atom.h    # engine atoms (see note)
//      ./mulle_js_stdlib    > mulle_js_stdlib.h   # the library itself
//
//  Why MulleJS needs its own: mquickjs takes the standard library as a
//  parameter to JS_NewContext(), and JS_NewObjectClassUser() refuses any
//  class_id at or beyond the library's class_count. The stock library declares
//  no user classes at all, so the Objective-C bridge has nowhere to put its
//  wrappers. Declaring them here gives the bridge the "id" and "void *" classes
//  it needs, and makes that a property of MulleJS rather than of the engine.
//
//  Generating this does not require rebuilding the engine: the atom header the
//  engine is compiled against lists only the predefined atoms, which no
//  standard library changes. The property names added here live in this
//  library's own atom table.
//
//  The two classes are declared here because classes must exist in the table.
//  Everything else the bridge adds -- objc_get_class and friends -- is not
//  declared here but registered at runtime with JS_NewCFunction(), so the
//  bridge can keep its host functions in its own source files.
//
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "mquickjs_build.h"
#include "mulle_js_stdlib_ids-private.h"

//
// The two wrapper classes.
//
// Their payload is a host pointer the engine never interprets, so there is
// nothing for JavaScript to construct and no finalizer: the engine must never
// release an Objective-C object, and a void * belongs to whoever passed it.
// Constructing one from JavaScript is a mistake, and mulle_js_userdata_constructor
// (see mulle_js_stdlib_ids-private.h) throws -- it is only named here, the emitted
// library references it by symbol and the embedding program defines it.
//
static const JSPropDef mulle_js_id_proto[] = {
   JS_PROP_END,
};

static const JSPropDef mulle_js_voidptr_proto[] = {
   JS_PROP_END,
};


static const JSClassDef mulle_js_id_class =
   JS_CLASS_DEF( "id", 0, mulle_js_userdata_constructor,
                 MULLE_JS_ID_USERDATA_CLASS, NULL, mulle_js_id_proto, NULL, NULL);

static const JSClassDef mulle_js_voidptr_class =
   JS_CLASS_DEF( "void *", 0, mulle_js_userdata_constructor,
                 MULLE_JS_VOIDPTR_USERDATA_CLASS, NULL, mulle_js_voidptr_proto,
                 NULL, NULL);


#define CONFIG_CLASS_MULLEJS

//
// mqjs_stdlib.c defines main(), which names the generated library "js_stdlib".
// Rename it so this program can publish the library under MulleJS's own name:
// the symbol ends up in libMulleJS, where a generic name would be a nuisance.
//
#define main   mqjs_stdlib_generic_main
#include "mqjs_stdlib.c"
#undef main


int   main( int argc, char **argv)
{
   return( build_atoms( "mulle_js_stdlib", js_global_object, js_c_function_decl,
                        argc, argv));
}
