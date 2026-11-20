//
//  mulle-js-objective-c.m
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
//
//  What is left of the old mujs bridge (see PHASE3-BRIDGE-FINDINGS.md).
//
//  The conversion and dispatch all used to live in this file; they are
//  Objective-C-runtime code and are now in mulle-js-objc-call-private.h, which
//  is engine-only plus MulleObjC so it can be type-checked on its own. What
//  stays here is the part that needs MulleJS itself:
//
//    - how an Objective-C object presents itself to JavaScript, which is a
//      category on each value class rather than a switch in the converter.
//
//  The bridge installs itself from -[MulleJS init] and not through the
//  includeJavaScript chain the other categories use. It cannot: mulle-objc
//  wants a category that overrides a method of another category to depend on
//  it, and the category the bridge followed -- MulleJS( Canvas) -- is in
//  MulleGraphicsJS, which depends on MulleJS. A library cannot depend on its
//  own dependent, so being part of that chain is not an option here.
//
//  The two hand-rolled lookups the mujs version needed are gone. It passed
//  lookup_infraclass_by_name()/lookup_selector_by_name() to js_enable_objective_c
//  so the parser could turn the receiver of [recv a:x] into a class. Selector
//  resolution is no longer an engine concern at all -- the send desugars to a
//  method call and the bridge resolves the selector -- and the class lookup
//  moved from the parser to the send: the engine asks for it while it evaluates
//  the receiver, when the name turns out not to be a variable.
//
//  So `[NSString stringWithString:@"x"]` resolves NSString at the send, through
//  the hook installed in mulle_js_objc_init(). The bridge used to install a global
//  per class instead, which resolved only what existed when the context was
//  created, could not name a class whose name was already taken, and put the
//  whole universe into the global object. Resolving per send needs none of
//  that, and it is what Objective-C does: a class name is just a name, and
//  which classes exist is the runtime's answer, not a snapshot.
//
#include "mulle-js-objective-c.h"

#import "import-private.h"

#import "MulleJS.h"

#import "mulle-js-objc-call-private.h"


//
// The seven conversions, one per value class. Being categories rather than a
// switch in one function is what lets a new value class be added by adding a
// category, and it is how NSNull stays out of the *value* classes: it answers
// isNull, and the converter turns that into JS null.
//
@implementation NSObject( MulleJSObjectCode)

- (enum MulleJSObjectCode) jsObjectType
{
   return( isObject);
}

@end


@implementation NSNumber( MulleJSObjectCode)

- (enum MulleJSObjectCode) jsObjectType
{
   return( isNumber);
}

@end


@implementation _MulleObjCBoolNumber( MulleJSObjectCode)

- (enum MulleJSObjectCode) jsObjectType
{
   return( isBoolean);
}

@end


@implementation NSString( MulleJSObjectCode)

- (enum MulleJSObjectCode) jsObjectType
{
   return( isString);
}

@end


@implementation NSDictionary( MulleJSObjectCode)

- (enum MulleJSObjectCode) jsObjectType
{
   return( isDictionary);
}

@end


@implementation NSArray( MulleJSObjectCode)

- (enum MulleJSObjectCode) jsObjectType
{
   return( isArray);
}

@end


@implementation NSNull( MulleJSObjectCode)

- (enum MulleJSObjectCode) jsObjectType
{
   return( isNull);
}

@end


//
// The public entry point. What it installs is in the private header; it is
// non-static only because the bridge is a library, not a header-only unit.
//
void   mulle_js_init_objc( JSContext *ctx)
{
   mulle_js_objc_init( ctx);
}


//
// The counterpart of the above, before the context is freed.
//
// Only the JavaScript methods have anything to undo: the globals, the hook and
// the syntax all live in the context and disappear with it. The functions a
// class was given do not -- the runtime keeps the methods -- so what is dropped
// here is the bridge's references into the interpreter.
//
void   mulle_js_uninit_objc( JSContext *ctx)
{
   mulle_js_objc_uninit( ctx);
}

//
// There is no MulleJS( MulleJSObjectiveC) category installing the bridge. It
// used to be one, in the includeJavaScript chain, which put the syntax, the
// hook and the host globals in place at whatever point in the chain +load
// happened to give it -- after MulleJS( Canvas) in a build that linked
// MulleGraphicsJS, before it in a build that did not. -[MulleJS init] calls
// mulle_js_init_objc() before the chain instead: the bridge is MulleJS's own,
// it is what the categories in the chain build on, and this makes it first
// everywhere rather than somewhere.
//
