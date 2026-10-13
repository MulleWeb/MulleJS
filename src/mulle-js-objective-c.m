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
//      category on each value class rather than a switch in the converter;
//    - the includeJavaScript hook that MulleJS runs over its categories.
//
//  The two hand-rolled lookups the mujs version needed are gone. It passed
//  lookup_infraclass_by_name()/lookup_selector_by_name() to js_enable_objective_c
//  so the *parser* could turn the receiver of [recv a:x] into a class; this
//  engine's parser has no such hook, because the send desugars to an ordinary
//  method call on an ordinary expression.
//
//  So `[NSString stringWithString:@"x"]` resolves NSString the way JavaScript
//  resolves anything else -- as a global. That is what
//  mjs_objc_install_class_globals() is for, and the rules it applies to keep
//  naming a class from meaning "take over the global object" are there rather
//  than in the engine because they are a policy of this embedding, not a
//  property of the language.
//
#include "mulle-js-objective-c.h"

#import "import-private.h"

#import "MulleJS.h"

#import "mulle-js-objc-call-private.h"

// the complete universe type, because the class table is walked here
#import <mulle-objc-runtime/mulle-objc-universe-struct.h>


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
// Can this class name be written as a JavaScript variable at all?
//
// A name with a colon, a space or a leading digit in it can never appear as an
// identifier, so installing it would only add a global nobody can name. The
// rule is deliberately conservative: anything it is not sure about is left out,
// because the cost of leaving a class out is a clear "not defined", and the
// cost of putting a wrong one in is a global that shadows something.
//
static int   mjs_objc_is_class_name( char *name)
{
   unsigned char   c;

   if( ! name)
      return( 0);

   c = (unsigned char) *name;
   if( ! (c == '_' || c == '$' ||
          (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')))
      return( 0);

   while( (c = (unsigned char) *++name))
      if( ! (c == '_' || c == '$' ||
             (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
             (c >= '0' && c <= '9')))
         return( 0);

   return( 1);
}


//
// Install a global per class, so a class can be named in a send.
//
// Two rules, and both matter more than the feature:
//
//   - a name that already resolves is left alone. Every built-in and every
//     global the standard library installs wins, so a class called Object or
//     Function cannot shadow the real one -- it simply is not reachable this
//     way, which is the safe direction to fail in;
//   - only names that are usable as JavaScript identifiers are installed.
//
// The global object is held in a GCRef throughout: creating a wrapper's
// prototype allocates, and the collector is compacting, so a plain local would
// go stale partway through the walk.
//
static void   mjs_objc_install_class_globals( JSContext *ctx,
                                              struct _mulle_objc_universe *universe)
{
   struct _mulle_objc_infraclass   *infra;
   JSGCRef                         global_ref;
   JSValue                         existing;
   char                            *name;
   intptr_t                        classid;

   if( ! universe)
      return;

   JS_AddGCRef( ctx, &global_ref);
   global_ref.val = JS_GetGlobalObject( ctx);

   mulle_concurrent_hashmap_for( &universe->classtable, classid, infra)
   {
      name = (char *) _mulle_objc_infraclass_get_name( infra);
      if( ! mjs_objc_is_class_name( name))
         continue;

      existing = JS_GetPropertyStr( ctx, global_ref.val, name);
      if( ! JS_IsUndefined( existing))
         continue;

      /* the Class pointer as an object: an infraclass is only ever *used* as
         an id here -- as a receiver, where the isa is read back out of it */
      JS_SetPropertyStr( ctx, global_ref.val, name,
                         mjs_objc_value_from_object_userdata( ctx, (id) infra));
   }

   JS_DeleteGCRef( ctx, &global_ref);
}


//
// The public entry point. What it installs is in the private header; it is
// non-static only because the bridge is a library, not a header-only unit.
//
void   mulle_js_init_objc( JSContext *ctx)
{
   mjs_objc_init( ctx);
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
   mjs_objc_uninit( ctx);
}


@implementation MulleJS( MulleJSObjectiveC)


//
// Run by -[MulleJS init] over every category that defines it, in order of
// +load. That ordering is why the syntax and the hook are installed here rather
// than in -init: a category that wants to add globals of its own runs either
// before or after this one, and MulleJS is first in the chain.
//
- (void) includeJavaScript
{
   mulle_js_init_objc( _state);
   mjs_objc_install_class_globals( _state,
                                   mulle_objc_object_get_universe( self));
}

@end
