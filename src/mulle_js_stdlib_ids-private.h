//
//  mulle_js_stdlib_ids-private.h
//  MulleJS
//
//  Copyright (c) 2026 Nat! - Mulle kybernetiK.
//  All rights reserved.
//
//
//  Redistribution and use in source and binary forms, with or without
//  modification, are permitted provided that the following conditions are met:
//
//  Redistributions of source code must retain the above copyright notice, this
//  list of conditions and the following disclaimer.
//
//  Redistributions in binary form must reproduce the above copyright notice,
//  this list of conditions and the following disclaimer in the documentation
//  and/or other materials provided with the distribution.
//
//  Neither the name of Mulle kybernetiK nor the names of its contributors
//  may be used to endorse or promote products derived from this software
//  without specific prior written permission.
//
//  THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
//  AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
//  IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
//  ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
//  LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
//  CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
//  SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
//  INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
//  CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
//  ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
//  POSSIBILITY OF SUCH DAMAGE.
//

//
//  mulle_js_stdlib_ids.h
//  MulleJS
//
//  The user class ids the Objective-C bridge wraps host values in, and how
//  many the standard library declares.
//
//  This is deliberately a header of the embedding *program*, not of the
//  library: mquickjs takes the standard library as a parameter to
//  JS_NewContext(), so the program owns both the generated library and these
//  ids. They must agree with mulle_js_stdlib.c, which is what the standard
//  library is generated from.
//
//  Why the program has to declare them at all: mquickjs user classes start at
//  JS_CLASS_USER and JS_NewObjectClassUser() refuses a class_id at or beyond
//  the stdlib's class_count. The stock mqjs stdlib declares no user classes,
//  so userdata is not usable against it. MulleJS therefore generates its own
//  standard library declaring exactly these two.
//
#ifndef mulle_js_stdlib_ids_h__
#define mulle_js_stdlib_ids_h__

#include <mquickjs.h>

//
// "id" -- a mulle-objc object -- and "void *" -- a raw pointer. These are the
// two tags the mujs bridge used (MULLE_JS_ID_USERDATA_TAG and VOIDPTR_TAG),
// now class ids instead of tag strings.
//
// Neither class has a finalizer on purpose: the engine must never release an
// Objective-C object, so the bridge owns that lifetime.
//
#define MULLE_JS_ID_USERDATA_CLASS       (JS_CLASS_USER + 0)
#define MULLE_JS_VOIDPTR_USERDATA_CLASS  (JS_CLASS_USER + 1)

//
// The number of user classes declared by mulle_js_stdlib.c.
//
// JS_CLASS_COUNT is the engine's own knob, not a name of ours: the generated
// standard library header is written as
//
//     #ifndef JS_CLASS_COUNT
//     #define JS_CLASS_COUNT JS_CLASS_USER
//     #endif
//
// so whoever includes it has to say how many user classes were declared --
// the header sizes its finalizer table with it and hands it to the engine as
// the context's class_count. Defining it here, next to the two ids it counts,
// keeps the number from having to be repeated. (example.c does the same thing
// for its three classes.)
//
#define JS_CLASS_COUNT                   (JS_CLASS_USER + 2)

//
// The constructor the generated standard library installs on both classes.
//
// It is only ever named by the generator -- the emitted library references it
// by symbol -- so the generator does not define it, and it must not: the
// generator is a host program that links no engine, while throwing an error
// needs the engine. The embedding program defines it instead, which is where
// the generated library is compiled; see mulle_js_stdlib_probe.c.
//
JSValue   mulle_js_userdata_constructor( JSContext *ctx, JSValue *this_val,
                                    int argc, JSValue *argv);

#endif /* mulle_js_stdlib_ids_h__ */
