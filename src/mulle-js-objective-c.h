//
//  mulle-js-objective-c.h
//  MulleJS
//
//  Copyright (c) 2020 Nat! - Mulle kybernetiK.
//  Copyright (c) 2020 Codeon GmbH.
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
#ifndef mulle_js_objective_c__h__
#define mulle_js_objective_c__h__

#include <mquickjs.h>

//
// Install the Objective-C bridge into a context:
//
//   - switch the message-send syntax on                (JS_EnableObjectiveC)
//   - install the send hook                            (JS_SetObjCSendFunc)
//   - install the class lookup for a send's receiver   (JS_SetObjCClassLookupFunc)
//   - install the type names for a local declaration    (JS_SetObjCTypeNameFunc)
//   - register the host globals                        (JS_NewCFunction)
//
// The class lookup is asked for the name of a receiver that is not a variable,
// which is how [Foo bar] names a class without the class being a global: it is
// called per send, so a class that appears later is found like any other.
//
// The type-name lookup is asked for the word that starts a local declaration,
// which is what tells `NSString *s;` from `a * b;` -- the same tokens, and the
// engine has no types to tell them apart with. It is asked about text, so
// answering costs no string; a class name is a type name, because that is what
// it is in Objective-C, and the C and Foundation words a method body is written
// with are a list the bridge keeps -- the struct name NSRange included, since a
// value of one is carried as a JavaScript array like any other struct. A name
// that is none of those is not a type, so a
// declaration of one is the syntax error it would be in JavaScript instead of
// quietly becoming a variable of an unknown type.
//
// The globals are objc_get_class(), objc_call(), objc_register_selector(),
// objc_add_method() and objc(). They are registered at runtime rather than
// declared in a standard library, so a context has to be built with MulleJS's
// own library only for the two userdata classes the bridge wraps values in (see
// mulle_js_stdlib_ids-private.h) -- without those, wrapping an Objective-C
// object is refused by the engine.
//
// objc_add_method() is the one that goes the other way: it gives a class an
// Objective-C method that is implemented by a JavaScript function. A '+' in front
// of the selector names a class method ("+add:to:"), no sign an instance method,
// and the signature may be left out -- null -- for a method that is already
// compiled: the runtime has it, and it is the one that counts, so a stated
// signature is only checked against it.
//
// The names are JavaScript's, and they are the one place the project prefix is
// not used: `objc_` came from the mujs bridge, which took it from Apple's
// runtime API -- an API mulle-objc does not have, class lookup here being
// MulleObjCLookupClassByNameUTF8String(). They stay as they are for now so
// scripts do not churn, but the functions behind them do follow the tree:
// mulle_js_objc_get_class(), _call(), _register_selector(), _eval() and
// _add_method().
//
void   mulle_js_init_objc( JSContext *ctx);

//
// The counterpart, to be called before the context is freed.
//
// A JavaScript method is kept alive for the runtime, but the references into
// the interpreter are not, and the interpreter outlives nothing: the functions
// the bridge registered for `ctx` are forgotten here. The methods themselves
// stay on their classes -- the runtime has no way to take a method back -- so
// calling one afterwards reports that its JavaScript function is gone rather
// than following a dangling pointer.
//
void   mulle_js_uninit_objc( JSContext *ctx);

#endif
