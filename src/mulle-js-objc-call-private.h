/*
 *
 *  mulle-js-objc-call-private.h
 *  MulleJS
 *
 *  Copyright (c) 2026 Nat! - Mulle kybernetiK.
 *  All rights reserved.
 *
 *
 *  Redistribution and use in source and binary forms, with or without
 *  modification, are permitted provided that the following conditions are met:
 *
 *  Redistributions of source code must retain the above copyright notice, this
 *  list of conditions and the following disclaimer.
 *
 *  Redistributions in binary form must reproduce the above copyright notice,
 *  this list of conditions and the following disclaimer in the documentation
 *  and/or other materials provided with the distribution.
 *
 *  Neither the name of Mulle kybernetiK nor the names of its contributors
 *  may be used to endorse or promote products derived from this software
 *  without specific prior written permission.
 *
 *  THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
 *  AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 *  IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 *  ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
 *  LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
 *  CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
 *  SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
 *  INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
 *  CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
 *  ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 *  POSSIBILITY OF SUCH DAMAGE.
 *
 */

/*
 * mulle-js-objc-call.h - the Objective-C half of the bridge, ported from
 * mulle-js-objective-c.m (mujs) to mquickjs.
 *
 * This is step 4 of the port (see PHASE3-BRIDGE-FINDINGS.md). It is the part
 * that needs the Objective-C runtime: converting JavaScript values to method
 * arguments and Objective-C return values back to JavaScript, and the
 * JS_SetObjCSendFunc() hook that ties it to the message-send syntax.
 *
 * The two things that are different from the mujs version:
 *
 * 1. No value stack. mujs pushed results and read arguments by index; the hook
 *    is handed this_val and argv and must *return* a value. The stack shuffling
 *    is gone with it: the old code got an argument by pushing it at a known
 *    index ("ctxt.idx"), where this version simply passes the JSValue down. The
 *    recursive cases (arrays, structs, unions) had to juggle the stack around
 *    their recursion and no longer do.
 *
 * 2. The GC is compacting. mujs could hold a JSValue or a pointer into a JS
 *    string for as long as it liked. Here a value held in a plain C local goes
 *    stale the moment anything allocates, and JS_ToCString() only guarantees a
 *    5 byte scratch buffer. Every value that outlives a call is held in a
 *    JSGCRef, and every string that does is copied out first -- including
 *    before building an NSString, which allocates.
 *
 * The selector is assembled by the engine before the hook is called, so
 * rewrite_parameters() and its buffer juggling have no equivalent here.
 *
 * Enumeration is the one thing the VM has to do for the bridge: mquickjs has no
 * JS_GetOwnPropertyNames() and no property flag API, so a JavaScript object
 * cannot be walked from C at all. Both directions therefore go through the VM's
 * Object.keys() (mulle_js_objc_object_keys) -- which is what turns a plain
 * JavaScript object into an NSMutableDictionary on the way in. An
 * NSArray/NSDictionary coming back is iterated with Objective-C fast
 * enumeration, but a converted dictionary still needs its own toString(), and
 * that method cannot be made non enumerable: mquickjs keeps no attributes with
 * a property and its Object.defineProperty() reads only value/get/set, so the
 * name is reserved instead. The mujs version had JS_DONTENUM for this -- see
 * mulle_js_objc_attach_dictionary_to_string().
 */
#ifndef mulle_js_objc_call_h__
#define mulle_js_objc_call_h__

#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

#if defined( __has_include)
# if __has_include( <alloca.h>)
#  include <alloca.h>
# endif
#endif

#include "mquickjs.h"
#include "mulle-js-marshal-private.h"

#include <mulle-fprintf/mulle-fprintf.h>

#import <MulleObjC/MulleObjC.h>
#import <MulleObjCStandardFoundation/MulleObjCStandardFoundation.h>
#include <mulle-objc-runtime/mulle-metaabi.h>
#include <mulle-objc-runtime/mulle-objc-universe.h>


/*
 * How an Objective-C object presents itself to JavaScript. The category is
 * declared here and implemented in the bridge, so that adding the conversion
 * to a new value class is one change in one place.
 */
enum MulleJSObjectCode
{
   isArray,
   isBoolean,
   isDictionary,
   isNull,
   isNumber,
   isObject,
   isString
};


@interface NSObject( MulleJSObjectCode)

- (enum MulleJSObjectCode) jsObjectType;

@end


/*
 * mujs's NO_OBJECT: "I could not make an Objective-C object out of this".
 * It cannot be nil, because nil is a legitimate value (NSNull maps to it, and
 * an Objective-C method may return it).
 */
#define MULLE_JS_NO_OBJECT   ((id) (intptr_t) -1)


/*
 * The name of the method a converted dictionary carries.
 *
 * mquickjs cannot express "not enumerable" (see
 * mulle_js_objc_attach_dictionary_to_string), so the name is reserved instead: an
 * object the bridge built from an NSDictionary is expected to have it, and both
 * the formatter and the conversion back into a dictionary skip it. That is what
 * JS_DONTENUM did for the mujs version, where no such rule was needed.
 */
#define MULLE_JS_DICTIONARY_TOSTRING   "toString"


static int   mulle_js_objc_key_is_reserved( const char *key)
{
   return( ! strcmp( key, MULLE_JS_DICTIONARY_TOSTRING));
}


/*
 * Copies that must outlive the conversion of a single argument list.
 *
 * A `char *` argument (a C string) is passed to the Objective-C method as a
 * pointer, so the storage has to stay valid for the whole call. It cannot be
 * the JS string, because the method may call back into JavaScript and move it.
 * The buffer list is fixed because the number of arguments is bounded by the
 * method signature; running out is a bridge bug, not a caller error.
 */
#define MULLE_JS_MAX_TEMPS   32


/*
 * The most arguments a single method call can carry. A selector with more
 * colons than this does not exist in practice; exceeding it is a bridge bug,
 * and it is reported rather than silently truncated.
 */
#define MULLE_JS_MAX_ARGS    32

struct mulle_js_objc_temps
{
   void   *ptrs[ MULLE_JS_MAX_TEMPS];
   int    n;
};


static inline void   mulle_js_objc_temps_done( struct mulle_js_objc_temps *temps)
{
   int   i;

   for( i = 0; i < temps->n; i++)
      free( temps->ptrs[ i]);
   temps->n = 0;
}


static inline int   mulle_js_objc_temps_add( struct mulle_js_objc_temps *temps, void *p)
{
   if( temps->n >= MULLE_JS_MAX_TEMPS)
      return( -1);
   temps->ptrs[ temps->n++] = p;
   return( 0);
}


/*
 * Copy a JS string out as a NUL terminated C string that survives the call.
 *
 * JS_ToCString() writes into a 5 byte JSCStringBuf and otherwise points into
 * the JS string, which the compacting GC may move -- and creating an NSString
 * from it allocates. So the bytes are always copied, into the caller's stack
 * buffer when they fit and onto the heap (registered with `temps`) when they do
 * not.
 */
static char   *mulle_js_objc_copy_cstring( JSContext *ctx, JSValue v, char *buf,
                                      size_t buf_len, struct mulle_js_objc_temps *temps)
{
   JSCStringBuf   scratch;
   const char     *s;
   char           *copy;
   size_t         len;

   s = JS_ToCStringLen( ctx, &len, v, &scratch);
   if( ! s)
      return( NULL);

   if( len + 1 <= buf_len)
   {
      memcpy( buf, s, len);
      buf[ len] = 0;
      return( buf);
   }

   copy = malloc( len + 1);
   if( ! copy)
   {
      JS_ThrowOutOfMemory( ctx);
      return( NULL);
   }
   memcpy( copy, s, len);
   copy[ len] = 0;

   if( mulle_js_objc_temps_add( temps, copy))
   {
      free( copy);
      JS_ThrowInternalError( ctx, "too many string arguments");
      return( NULL);
   }
   return( copy);
}


/*
 * Wrap an Objective-C object for JavaScript.
 *
 * This replaces js_getglobal("Object") + js_getproperty("prototype") +
 * js_newuserdata(ID_TAG) + js_replace(): the point of that dance was to give
 * the userdata an Object.prototype, and JS_NewObjectClassUser() already builds
 * the wrapper on the class's prototype.
 */
static JSValue   mulle_js_objc_value_from_object( JSContext *ctx, id obj);


static JSValue   mulle_js_objc_value_from_object_userdata( JSContext *ctx, id obj)
{
   return( mulle_js_marshal_new_object_userdata( ctx, obj));
}


/*
 * An array's length.
 *
 * mquickjs has no direct equivalent of js_getlength(), so this reads the
 * "length" property. The value is rooted: converting it can allocate, and the
 * array it came from would move with the rest.
 */
static int   mulle_js_objc_array_length( JSContext *ctx, JSValue v)
{
   JSGCRef   len_ref;
   JSValue   len_val;
   int       n;

   len_val = JS_GetPropertyStr( ctx, v, "length");
   if( JS_IsException( len_val))
      return( -1);

   JS_AddGCRef( ctx, &len_ref);
   len_ref.val = len_val;
   if( JS_ToInt32( ctx, &n, len_ref.val))
      n = -1;
   JS_DeleteGCRef( ctx, &len_ref);
   return( n);
}


/*
 * One member of the global Object, rooted in `func_ref`.
 *
 * mquickjs gives no C API for enumerating an object, so the bridge has to reach
 * Object.keys by name. `func_ref` must already be registered with JS_AddGCRef().
 *
 * Returns 0 on success, -1 with an exception pending otherwise.
 */
static int   mulle_js_objc_object_function( JSContext *ctx, const char *name,
                                       JSGCRef *func_ref)
{
   JSGCRef   global_ref;
   JSGCRef   object_ref;

   JS_AddGCRef( ctx, &global_ref);
   JS_AddGCRef( ctx, &object_ref);

   global_ref.val = JS_GetGlobalObject( ctx);
   object_ref.val = JS_GetPropertyStr( ctx, global_ref.val, "Object");

   if( JS_IsException( object_ref.val))
   {
      JS_DeleteGCRef( ctx, &object_ref);
      JS_DeleteGCRef( ctx, &global_ref);
      return( -1);
   }

   func_ref->val = JS_GetPropertyStr( ctx, object_ref.val, name);

   JS_DeleteGCRef( ctx, &object_ref);
   JS_DeleteGCRef( ctx, &global_ref);

   if( JS_IsException( func_ref->val))
      return( -1);

   if( JS_IsUndefined( func_ref->val))
   {
      JS_ThrowInternalError( ctx, "the standard library has no Object.%s", name);
      return( -1);
   }
   return( 0);
}


/*
 * The own enumerable keys of a JavaScript object, as a rooted array.
 *
 * There is no way to enumerate a JavaScript object from C in mquickjs, so this
 * calls the VM's Object.keys(). Everything it holds is rooted: creating the
 * "Object" name and looking the member up both allocate, and the collector
 * moves whatever it finds.
 *
 * `keys` must already be registered with JS_AddGCRef().
 *
 * Returns 0 on success, -1 with an exception pending otherwise.
 */
static int   mulle_js_objc_object_keys( JSContext *ctx, JSValue obj, JSGCRef *keys)
{
   JSGCRef   obj_ref;
   JSGCRef   func_ref;
   JSValue   rval;

   JS_AddGCRef( ctx, &obj_ref);
   JS_AddGCRef( ctx, &func_ref);
   obj_ref.val  = obj;
   func_ref.val = JS_UNDEFINED;

   if( mulle_js_objc_object_function( ctx, "keys", &func_ref))
   {
      JS_DeleteGCRef( ctx, &func_ref);
      JS_DeleteGCRef( ctx, &obj_ref);
      return( -1);
   }

   if( JS_StackCheck( ctx, 3))
   {
      JS_DeleteGCRef( ctx, &func_ref);
      JS_DeleteGCRef( ctx, &obj_ref);
      return( -1);
   }

   /* the VM's calling convention: the arguments last to first, then the
      function, then the this value (JS_Call() pops them again) */
   JS_PushArg( ctx, obj_ref.val);
   JS_PushArg( ctx, func_ref.val);
   JS_PushArg( ctx, JS_NULL);
   rval = JS_Call( ctx, 1);

   JS_DeleteGCRef( ctx, &func_ref);
   JS_DeleteGCRef( ctx, &obj_ref);

   if( JS_IsException( rval))
      return( -1);

   keys->val = rval;
   return( 0);
}


/*
 * The keys of an object in the order the formatter below prints them.
 *
 * Sorted, because that is what the mujs version effectively did: its property
 * iterator walked a tree ordered by property name and prepended as it went, so
 * `for (key in obj)` yielded the keys in ascending order. The goldens record
 * that (20-returnvalue/dictionary-rval is alphabetical even though the
 * NSDictionary is not), so it is behaviour, not an accident of the old engine.
 *
 * `keys` must already hold an Object.keys() array and be registered with
 * JS_AddGCRef(), which is what keeps it valid across this call.
 *
 * Returns 0 on success, -1 with an exception pending otherwise.
 */
static int   mulle_js_objc_sort_keys( JSContext *ctx, JSGCRef *keys)
{
   JSGCRef   func_ref;
   JSValue   rval;

   JS_AddGCRef( ctx, &func_ref);
   func_ref.val = JS_GetPropertyStr( ctx, keys->val, "sort");

   if( JS_IsException( func_ref.val) || JS_IsUndefined( func_ref.val))
   {
      if( ! JS_IsException( func_ref.val))
         JS_ThrowInternalError( ctx, "the standard library has no Array.sort");
      JS_DeleteGCRef( ctx, &func_ref);
      return( -1);
   }

   if( JS_StackCheck( ctx, 2))
   {
      JS_DeleteGCRef( ctx, &func_ref);
      return( -1);
   }

   /* keys.sort(): no arguments, the array is the this value */
   JS_PushArg( ctx, func_ref.val);
   JS_PushArg( ctx, keys->val);
   rval = JS_Call( ctx, 0);

   JS_DeleteGCRef( ctx, &func_ref);

   if( JS_IsException( rval))
      return( -1);
   return( 0);
}


/*
 * The toString() of a JavaScript value made from an NSDictionary.
 *
 * The format is the one the mujs bridge produced, because
 * 20-returnvalue/dictionary-rval prints it: "{ key: value, ... }", with ", "
 * between the entries, a space after the opening brace and the keys in sorted
 * order (see mulle_js_objc_sort_keys). A value that is itself an object prints as
 * "[object Object]": mujs tested for an object before asking for its string, so
 * a nested collection stays flat, and the goldens were written against that.
 *
 * The keys come from the VM (mulle_js_objc_object_keys); the text is accumulated in
 * an NSMutableString, so no string buffer is maintained here.
 */
static JSValue   mulle_js_objc_dictionary_to_string( JSContext *ctx, JSValue *this_val,
                                               int argc, JSValue *argv)
{
   struct mulle_js_objc_temps   temps;
   NSMutableString         *text;
   JSGCRef                 this_ref;
   JSGCRef                 keys_ref;
   JSGCRef                 key_ref;
   JSGCRef                 value_ref;
   JSValue                 v;
   char                    *c;
   int                     emitted;
   int                     n;
   int                     i;
   int                     r;

   (void) argc;
   (void) argv;

   temps.n = 0;

   JS_AddGCRef( ctx, &this_ref);
   JS_AddGCRef( ctx, &keys_ref);
   JS_AddGCRef( ctx, &key_ref);
   JS_AddGCRef( ctx, &value_ref);
   this_ref.val  = *this_val;
   keys_ref.val  = JS_UNDEFINED;
   key_ref.val   = JS_UNDEFINED;
   value_ref.val = JS_UNDEFINED;

   n       = 0;
   emitted = 0;

   r = mulle_js_objc_object_keys( ctx, this_ref.val, &keys_ref);
   if( ! r)
      r = mulle_js_objc_sort_keys( ctx, &keys_ref);
   if( ! r)
   {
      n = mulle_js_objc_array_length( ctx, keys_ref.val);
      if( n < 0)
         r = 1;
   }

   text = [NSMutableString string];
   [text appendString:@"{"];

   for( i = 0; ! r && i < n; i++)
   {
      char   stack_buf[ 256];

      key_ref.val = JS_GetPropertyUint32( ctx, keys_ref.val, (uint32_t) i);
      if( JS_IsException( key_ref.val))
      {
         r = 1;
         break;
      }

      c = mulle_js_objc_copy_cstring( ctx, key_ref.val, stack_buf,
                                 sizeof( stack_buf), &temps);
      if( ! c)
      {
         r = 1;
         break;
      }

      /* the dictionary's own toString() is not an entry of it, the way a
         JS_DONTENUM property was not one for mujs */
      if( mulle_js_objc_key_is_reserved( c))
      {
         mulle_js_objc_temps_done( &temps);
         continue;
      }

      if( emitted)
         [text appendString:@","];
      [text appendString:@" "];
      [text appendString:[NSString stringWithUTF8String:c]];
      [text appendString:@": "];
      ++emitted;

      v             = JS_GetPropertyStr( ctx, this_ref.val, c);
      value_ref.val = v;
      if( JS_IsException( v))
      {
         r = 1;
         break;
      }

      if( JS_IsNull( v))
         [text appendString:@"null"];
      else
      if( JS_IsUndefined( v))
         [text appendString:@"undefined"];
      else
      if( JS_IsBool( v) || JS_IsNumber( ctx, v) || JS_IsString( ctx, v))
      {
         value_ref.val = JS_ToString( ctx, v);
         c = mulle_js_objc_copy_cstring( ctx, value_ref.val, stack_buf,
                                    sizeof( stack_buf), &temps);
         if( ! c)
         {
            r = 1;
            break;
         }
         [text appendString:[NSString stringWithUTF8String:c]];
      }
      else
         [text appendString:@"[object Object]"];

      /* the text holds the bytes now and the temp list is small, so this
         iteration's copies are released again */
      mulle_js_objc_temps_done( &temps);
   }

   if( ! r)
      [text appendString:@"}"];

   mulle_js_objc_temps_done( &temps);
   JS_DeleteGCRef( ctx, &value_ref);
   JS_DeleteGCRef( ctx, &key_ref);
   JS_DeleteGCRef( ctx, &keys_ref);
   JS_DeleteGCRef( ctx, &this_ref);

   if( r)
      return( JS_EXCEPTION);

   return( JS_NewString( ctx, [text UTF8String]));
}


/*
 * Give a dictionary the toString() that prints it.
 *
 * A plain JavaScript object has no prototype of its own to carry the method,
 * and the standard library declares only the two wrapper classes, so the method
 * is attached to the object itself.
 *
 * The mujs version defined it with JS_DONTENUM so that it would not show up as
 * a property of the object. mquickjs cannot do that: a property carries no
 * attributes, and its Object.defineProperty() ignores the descriptor's
 * enumerable flag, so this property is enumerable however it is created. The
 * name is reserved instead -- see mulle_js_objc_key_is_reserved() and
 * MULLE_JS_DICTIONARY_TOSTRING.
 *
 * Returns 0 on success, -1 with an exception pending otherwise.
 */
static int   mulle_js_objc_attach_dictionary_to_string( JSContext *ctx, JSValue obj)
{
   JSGCRef   obj_ref;
   JSGCRef   fn_ref;
   JSValue   rval;

   JS_AddGCRef( ctx, &obj_ref);
   JS_AddGCRef( ctx, &fn_ref);
   obj_ref.val = obj;
   fn_ref.val  = JS_NewCFunction( ctx, mulle_js_objc_dictionary_to_string,
                                  MULLE_JS_DICTIONARY_TOSTRING, 0);

   rval = JS_EXCEPTION;
   if( ! JS_IsException( fn_ref.val))
      rval = JS_SetPropertyStr( ctx, obj_ref.val, MULLE_JS_DICTIONARY_TOSTRING,
                                fn_ref.val);

   JS_DeleteGCRef( ctx, &fn_ref);
   JS_DeleteGCRef( ctx, &obj_ref);

   return( JS_IsException( rval) ? -1 : 0);
}


/*
 * An Objective-C object becomes a JavaScript value. Value classes become their
 * JavaScript equivalent, NSArray/NSDictionary are converted element by element,
 * and everything else is wrapped as an "id" userdata that can be used as a
 * receiver or argument of further calls.
 */
static JSValue   mulle_js_objc_value_from_object( JSContext *ctx, id obj)
{
   JSGCRef   array_ref;
   id        value;
   id        key;
   JSValue   rval;
   int       i;
   int       n;

   if( ! obj)
      return( JS_NULL);

   switch( [obj jsObjectType])
   {
   default :
      return( JS_NULL);

   case isNull :
      return( JS_NULL);

   case isString :
      return( JS_NewString( ctx, [obj UTF8String]));

   case isBoolean :
      return( JS_NewBool( (int) [obj boolValue]));

   case isNumber :
      return( JS_NewFloat64( ctx, (double) [obj doubleValue]));

   case isArray :
      /* counted in its own pass: JS_NewArray() wants the length up front, and
         asking the array for a count would assume a method this code does not
         otherwise need */
      n = 0;
      for( value in obj)
         ++n;

      rval = JS_NewArray( ctx, n);

      /* rooted: the recursive conversion allocates, and the array is held
         across all of it */
      JS_PushGCRef( ctx, &array_ref);
      array_ref.val = rval;

      i = 0;
      for( value in obj)
      {
         JSValue   elem;

         elem = mulle_js_objc_value_from_object( ctx, value);
         JS_SetPropertyUint32( ctx, array_ref.val, (uint32_t) i, elem);
         ++i;
      }

      rval = array_ref.val;
      JS_PopGCRef( ctx, &array_ref);
      return( rval);

   case isDictionary :
      rval = JS_NewObject( ctx);

      JS_PushGCRef( ctx, &array_ref);
      array_ref.val = rval;

      for( key in obj)
      {
         value = [obj objectForKey:key];
         JS_SetPropertyStr( ctx, array_ref.val,
                            [[key description] UTF8String],
                            mulle_js_objc_value_from_object( ctx, value));
      }

      /*
       * The dictionary carries its own toString(), which is what makes
       * `print('value: ' + dict.toString())` print the dictionary instead of
       * "[object Object]".
       */
      if( mulle_js_objc_attach_dictionary_to_string( ctx, array_ref.val))
      {
         JS_PopGCRef( ctx, &array_ref);
         return( JS_EXCEPTION);
      }

      rval = array_ref.val;
      JS_PopGCRef( ctx, &array_ref);
      return( rval);

   case isObject :
      break;
   }

   return( mulle_js_objc_value_from_object_userdata( ctx, obj));
}


/*
 * JavaScript value to Objective-C object, for an `id` argument.
 *
 * Numbers, strings and booleans are accepted directly and become NSNumber /
 * NSString, an "id" userdata unwraps to the object it holds, an array becomes
 * an NSArray, and a plain JavaScript object an NSMutableDictionary.
 *
 * A plain JavaScript object has no conversion yet -- see the note at the top of
 * the file. It is refused rather than passed through, so a caller gets a clear
 * error instead of a partially converted argument.
 *
 * null is nil, which is `allow_nil`: JavaScript's null is Objective-C's nil
 * everywhere the two meet -- a null that came back from a method that returned
 * nil goes in again as nil, and `[nil foo]` is a send to nil. That is the whole
 * reason MULLE_JS_NO_OBJECT exists and is not nil.
 *
 * Inside a collection it cannot be: an NSArray or NSDictionary does not hold
 * nil, so an element or value that is null is NSNull there, which is what
 * NSNull is for. A script that means NSNull outside a collection asks for it
 * (objc( 'NSNull', 'null')), and that is a userdata like any other object.
 */
static id   mulle_js_objc_object_from_value( JSContext *ctx, JSValue v,
                                        struct mulle_js_objc_temps *temps,
                                        int allow_nil)
{
   JSCStringBuf            buf;
   JSGCRef                 elem_ref;
   NSMutableArray          *array;
   id                      obj;
   NSString                *s;
   char                    stack_buf[ 256];
   char                    *c;
   double                  d;
   int                     i;
   int                     n;

   if( JS_IsException( v))
      return( MULLE_JS_NO_OBJECT);

   if( JS_IsNull( v))
      return( allow_nil ? nil : [NSNull null]);

   if( JS_IsBool( v))
      return( [NSNumber numberWithBool:(BOOL) (v == JS_TRUE)]);

   if( JS_IsNumber( ctx, v))
   {
      if( JS_ToNumber( ctx, &d, v))
         return( MULLE_JS_NO_OBJECT);
      return( [NSNumber numberWithDouble:d]);
   }

   if( JS_IsString( ctx, v))
   {
      c = mulle_js_objc_copy_cstring( ctx, v, stack_buf, sizeof( stack_buf), temps);
      if( ! c)
         return( MULLE_JS_NO_OBJECT);
      /* built from the copy, never from the JS string: see the file comment */
      s = [NSString stringWithUTF8String:c];
      return( s);
   }

   if( JS_IsArray( ctx, v))
   {
      n = mulle_js_objc_array_length( ctx, v);
      if( n < 0)
         return( MULLE_JS_NO_OBJECT);

      array = [NSMutableArray arrayWithCapacity:(NSUInteger) n];

      JS_AddGCRef( ctx, &elem_ref);
      for( i = 0; i < n; i++)
      {
         elem_ref.val = JS_GetPropertyUint32( ctx, v, (uint32_t) i);
         /* an element cannot be nil, so a null one is NSNull -- see above */
         obj          = mulle_js_objc_object_from_value( ctx, elem_ref.val, temps, 0);
         if( obj == MULLE_JS_NO_OBJECT)
         {
            JS_DeleteGCRef( ctx, &elem_ref);
            return( MULLE_JS_NO_OBJECT);
         }
         [array addObject:obj];
      }
      JS_DeleteGCRef( ctx, &elem_ref);
      return( array);
   }

   /*
    * A plain JavaScript object becomes an NSMutableDictionary.
    *
    * The keys have to come from the VM, because mquickjs cannot enumerate an
    * object from C -- see mulle_js_objc_object_keys(). A value that cannot be
    * converted fails the whole dictionary, as it did in the mujs version,
    * rather than leaving a hole in it.
    */
   if( JS_GetClassID( ctx, v) == JS_CLASS_OBJECT)
   {
      NSMutableDictionary   *dict;
      JSGCRef               keys_ref;
      JSGCRef               key_ref;
      JSGCRef               value_ref;
      int                   r;
      int                   n;
      int                   i;

      JS_AddGCRef( ctx, &keys_ref);
      JS_AddGCRef( ctx, &key_ref);
      JS_AddGCRef( ctx, &value_ref);
      keys_ref.val  = JS_UNDEFINED;
      key_ref.val   = JS_UNDEFINED;
      value_ref.val = JS_UNDEFINED;

      dict = [NSMutableDictionary dictionary];
      n    = 0;
      r    = mulle_js_objc_object_keys( ctx, v, &keys_ref);
      if( ! r)
      {
         n = mulle_js_objc_array_length( ctx, keys_ref.val);
         if( n < 0)
            r = 1;
      }

      for( i = 0; ! r && i < n; i++)
      {
         char   stack_buf[ 256];
         char   *c;

         key_ref.val = JS_GetPropertyUint32( ctx, keys_ref.val, (uint32_t) i);
         if( JS_IsException( key_ref.val))
         {
            r = 1;
            break;
         }

         c = mulle_js_objc_copy_cstring( ctx, key_ref.val, stack_buf,
                                    sizeof( stack_buf), temps);
         if( ! c)
         {
            r = 1;
            break;
         }

         value_ref.val = JS_GetPropertyStr( ctx, v, c);
         if( JS_IsException( value_ref.val))
         {
            r = 1;
            break;
         }

         /*
          * The bridge's own marker. An object that came from an NSDictionary
          * carries the toString() that mulle_js_objc_attach_dictionary_to_string()
          * gave it, and it cannot be made non enumerable, so it has to be
          * recognised here rather than filtered out by the engine. Only a
          * function is skipped: a value of the caller's own that happens to
          * have the same name is data like any other.
          */
         if( mulle_js_objc_key_is_reserved( c) &&
             JS_IsFunction( ctx, value_ref.val))
            continue;

         obj = mulle_js_objc_object_from_value( ctx, value_ref.val, temps, 0);
         if( obj == MULLE_JS_NO_OBJECT)
         {
            r = 1;
            break;
         }

         [dict setObject:obj
                  forKey:[NSString stringWithUTF8String:c]];
      }

      JS_DeleteGCRef( ctx, &value_ref);
      JS_DeleteGCRef( ctx, &key_ref);
      JS_DeleteGCRef( ctx, &keys_ref);

      if( r)
         return( MULLE_JS_NO_OBJECT);
      return( dict);
   }

   if( JS_GetClassID( ctx, v) == MULLE_JS_ID_USERDATA_CLASS)
      return( (id) JS_GetOpaque( ctx, v));

   if( JS_GetClassID( ctx, v) == MULLE_JS_VOIDPTR_USERDATA_CLASS)
      return( (id) JS_GetOpaque( ctx, v));

   (void) buf;
   return( MULLE_JS_NO_OBJECT);
}


/*
 * Build one method argument in the MetaABI writer.
 *
 * `ptype` is the argument's Objective-C type encoding, in and out. The
 * recursive cases advance it past what they consumed, exactly as the mujs
 * version advanced ctxt->type: the encodings of a struct's members follow the
 * struct's own encoding inline, and a member that is itself an aggregate
 * consumes more than one character. A scalar leaves it alone, because the
 * caller advances between members.
 *
 * Returns 0 on success, -1 if the value cannot be converted.
 */
static int   mulle_js_objc_build_argument( JSContext *ctx,
                                      struct mulle_metaabi_writer *ap,
                                      char **ptype, JSValue v,
                                      struct mulle_js_objc_temps *temps)
{
   JSGCRef        elem_ref;
   BOOL           flag;
   double         d;
   char           *c;
   char           *s;
   char           *type;
   id             obj;
   int            i;
   int            n;
   int32_t        i32;

   type = *ptype;

   switch( *type)
   {
   case _C_ID :
      obj = mulle_js_objc_object_from_value( ctx, v, temps, 1);
      if( obj == MULLE_JS_NO_OBJECT)
         return( -1);
      mulle_metaabi_push_pointer( ap[0], obj);
      return( 0);

   case _C_PTR :
      if( JS_GetClassID( ctx, v) != MULLE_JS_VOIDPTR_USERDATA_CLASS)
         return( -1);
      mulle_metaabi_push_pointer( ap[0], JS_GetOpaque( ctx, v));
      return( 0);

   case _C_CHARPTR :
      if( ! JS_IsString( ctx, v))
         return( -1);
      /*
       * Heap only, never the stack buffer: this pointer is an argument of a
       * call made after this function has returned, so a stack copy would be
       * dead by the time the method reads it -- which is what made a short
       * `[context useFontWithNameUTF8String:"sans"]` arrive as garbage. Points
       * into a JS string are not an option either: the compacting collector
       * can move them. So: copy, register with `temps`, freed after the call.
       */
      c = mulle_js_objc_copy_cstring( ctx, v, NULL, 0, temps);
      if( ! c)
         return( -1);
      mulle_metaabi_push_pointer( ap[0], c);
      return( 0);

   case _C_BOOL :
      /* promoted to int in the MetaABI */
      flag = (JS_IsBool( v) ? (v == JS_TRUE) : 0);
      mulle_metaabi_push_int( ap[0], flag);
      return( 0);

   case _C_CHR :
      if( JS_ToInt32( ctx, &i, v))
         return( -1);
      mulle_metaabi_push_char( ap[0], i);
      return( 0);

   case _C_SHT :
      if( JS_ToInt32( ctx, &i, v))
         return( -1);
      mulle_metaabi_push_short( ap[0], i);
      return( 0);

   case _C_INT :
      if( JS_ToInt32( ctx, &i, v))
         return( -1);
      mulle_metaabi_push_int( ap[0], i);
      return( 0);

   case _C_SEL :
      if( JS_ToInt32( ctx, &i32, v))
         return( -1);
      mulle_metaabi_push_int32( ap[0], i32);
      return( 0);

   case _C_UCHR :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_unsignedchar( ap[0], mulle_js_marshal_unsignedint_from_number( d));
      return( 0);

   case _C_USHT :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_unsignedshort( ap[0], mulle_js_marshal_unsignedint_from_number( d));
      return( 0);

   case _C_UINT :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_unsignedint( ap[0], mulle_js_marshal_unsignedint_from_number( d));
      return( 0);

   case _C_LNG :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_long( ap[0], mulle_js_marshal_long_from_number( d));
      return( 0);

   case _C_ULNG :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_unsignedlong( ap[0], mulle_js_marshal_unsignedlong_from_number( d));
      return( 0);

   case _C_FLT :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_float( ap[0], d);
      return( 0);

   case _C_DBL :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_double( ap[0], d);
      return( 0);

#ifdef _C_LNG_DBL
   case _C_LNG_DBL :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_longdouble( ap[0], d);
      return( 0);
#endif

   case _C_LNG_LNG :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_longlong( ap[0], mulle_js_marshal_longlong_from_number( d));
      return( 0);

   case _C_ULNG_LNG :
      if( JS_ToNumber( ctx, &d, v))
         return( -1);
      mulle_metaabi_push_unsignedlonglong( ap[0], mulle_js_marshal_unsignedlonglong_from_number( d));
      return( 0);

   case _C_STRUCT_E :
      return( 0);

   case _C_ARY_B :
      if( ! JS_IsArray( ctx, v))
         return( -1);
      ++type;
      n = mulle_js_objc_array_length( ctx, v);
      if( n < 0)
         return( -1);

      JS_AddGCRef( ctx, &elem_ref);
      for( i = 0; i < n; i++)
      {
         elem_ref.val = JS_GetPropertyUint32( ctx, v, (uint32_t) i);
         if( mulle_js_objc_build_argument( ctx, ap, &type, elem_ref.val, temps))
         {
            JS_DeleteGCRef( ctx, &elem_ref);
            return( -1);
         }
      }
      JS_DeleteGCRef( ctx, &elem_ref);
      *ptype = type;
      return( 0);

   case _C_STRUCT_B :
      if( ! JS_IsArray( ctx, v))
         return( -1);

      n = mulle_js_objc_array_length( ctx, v);
      if( n < 0)
         return( -1);

      s = strchr( type, '=');
      if( s)
         type = s;

      JS_AddGCRef( ctx, &elem_ref);
      for( i = 0; i < n; i++)
      {
         ++type;
         elem_ref.val = JS_GetPropertyUint32( ctx, v, (uint32_t) i);
         if( mulle_js_objc_build_argument( ctx, ap, &type, elem_ref.val, temps))
         {
            JS_DeleteGCRef( ctx, &elem_ref);
            return( -1);
         }
      }
      JS_DeleteGCRef( ctx, &elem_ref);

      if( *++type != _C_STRUCT_E)
         return( -1);

      *ptype = type;
      return( 0);

   case _C_UNION_B :
      /* only the first member is written: a union's members overlap, and the
         MetaABI passes the largest, so the first is the one to fill */
      ++type;
      return( mulle_js_objc_build_argument( ctx, ap, &type, v, temps));

   default :
      return( -1);
   }
}


/*
 * The MetaABI struct return, as a JavaScript value.
 */
static JSValue   mulle_js_objc_value_from_metaabi( JSContext *ctx, char *type,
                                              struct mulle_metaabi_reader *ap)
{
   JSGCRef   array_ref;
   JSValue   rval;
   id        obj;
   char      *s;
   int       i;
   int       n;
   long      l;
   long long ll;

   switch( *type)
   {
   case _C_ID :
      obj = mulle_metaabi_next_pointer( ap[0], id);
      return( mulle_js_objc_value_from_object( ctx, obj));

   case _C_PTR :
      return( mulle_js_marshal_new_voidptr_userdata( ctx,
                        mulle_metaabi_next_pointer( ap[0], void *)));

   case _C_CHARPTR :
      s = mulle_metaabi_next_pointer( ap[0], char *);
      if( ! s)
         return( JS_NULL);
      return( JS_NewString( ctx, s));

#ifdef _C_BOOL
   case _C_BOOL :
      i = mulle_metaabi_next_int( ap[0]);
      return( JS_NewBool( i));
#endif

   case _C_CHR :
      return( JS_NewInt32( ctx, mulle_metaabi_next_char( ap[0])));

   case _C_SHT :
      return( JS_NewInt32( ctx, mulle_metaabi_next_short( ap[0])));

   case _C_INT :
      return( JS_NewInt32( ctx, mulle_metaabi_next_int( ap[0])));

   case _C_LNG :
      l = mulle_metaabi_next_integer( ap[0], long);
      return( JS_NewFloat64( ctx, (double) l));

   case _C_LNG_LNG :
      ll = mulle_metaabi_next_integer( ap[0], long long);
      return( JS_NewFloat64( ctx, (double) ll));

   case _C_UCHR :
      return( JS_NewInt32( ctx, (int32_t) mulle_metaabi_next_unsignedchar( ap[0])));

   case _C_USHT :
      return( JS_NewInt32( ctx, (int32_t) mulle_metaabi_next_unsignedshort( ap[0])));

   case _C_UINT :
      return( JS_NewUint32( ctx, mulle_metaabi_next_unsignedint( ap[0])));

   case _C_ULNG :
      return( JS_NewFloat64( ctx,
                 (double) mulle_metaabi_next_unsignedlong( ap[0])));

   case _C_ULNG_LNG :
      return( JS_NewFloat64( ctx,
                 (double) mulle_metaabi_next_unsignedlonglong( ap[0])));

   case _C_FLT :
      return( JS_NewFloat64( ctx, (double) mulle_metaabi_next_float( ap[0])));

   case _C_DBL :
      return( JS_NewFloat64( ctx, mulle_metaabi_next_double( ap[0])));

#ifdef _C_LNG_DBL
   case _C_LNG_DBL :
      return( JS_NewFloat64( ctx, (double) mulle_metaabi_next_longdouble( ap[0])));
#endif

   case _C_ARY_B :
      s = type + 1;
      n = atoi( s);
      while( *s >= '0' && *s <= '9')
         ++s;

      rval = JS_NewArray( ctx, n);
      JS_PushGCRef( ctx, &array_ref);
      array_ref.val = rval;

      for( i = 0; i < n; i++)
      {
         JSValue   elem;

         elem = mulle_js_objc_value_from_metaabi( ctx, s, ap);
         if( JS_IsException( elem))
         {
            JS_PopGCRef( ctx, &array_ref);
            return( elem);
         }
         JS_SetPropertyUint32( ctx, array_ref.val, (uint32_t) i, elem);
      }

      rval = array_ref.val;
      JS_PopGCRef( ctx, &array_ref);
      return( rval);

   case _C_STRUCT_B :
      i = 0;
      s = strchr( type, '=');
      if( ! s)
         s = type;

      rval = JS_NewArray( ctx, 0);
      JS_PushGCRef( ctx, &array_ref);
      array_ref.val = rval;

      ++s;
      while( *s != _C_STRUCT_E)
      {
         JSValue   elem;

         elem = mulle_js_objc_value_from_metaabi( ctx, s, ap);
         if( JS_IsException( elem))
         {
            JS_PopGCRef( ctx, &array_ref);
            return( elem);
         }
         JS_SetPropertyUint32( ctx, array_ref.val, (uint32_t) i, elem);
         ++i;
         s = _mulle_objc_signature_supply_typeinfo( s, NULL, NULL);
      }

      rval = array_ref.val;
      JS_PopGCRef( ctx, &array_ref);
      return( rval);

   case _C_UNION_B :
      /* the first member, like the mujs version: there is no way to tell which
         one is live */
      i = 0;
      s = strchr( type, '=');
      if( ! s)
         s = type;

      ++s;
      while( *s != _C_UNION_E)
      {
         if( i == 0)
            return( mulle_js_objc_value_from_metaabi( ctx, s, ap));
         ++i;
         s = _mulle_objc_signature_supply_typeinfo( s, NULL, NULL);
      }
      return( JS_UNDEFINED);

   default :
      return( JS_UNDEFINED);
   }
}


/*
 * A void * sized return value, as a JavaScript value.
 *
 * "void * sized" is how the MetaABI describes any return that fits in a
 * pointer register, which includes ints, chars and pointers, so the type
 * encoding decides how to read it.
 */
static JSValue   mulle_js_objc_value_from_voidptr( JSContext *ctx, char *type,
                                              void *rval)
{
   switch( *type)
   {
   case _C_CLASS :
   case _C_ID :
      return( mulle_js_objc_value_from_object( ctx, rval));

   case _C_PTR :
      return( mulle_js_marshal_new_voidptr_userdata( ctx, rval));

   case _C_CHARPTR :
      return( rval ? JS_NewString( ctx, (char *) rval) : JS_NULL);

#ifdef _C_BOOL
   case _C_BOOL :
      return( JS_NewBool( rval != NULL));
#endif

   case _C_CHR :
   case _C_SHT :
   case _C_INT :
   case _C_LNG :
   case _C_LNG_LNG :
      return( JS_NewFloat64( ctx, (double) (intptr_t) rval));

   case _C_UCHR :
   case _C_USHT :
   case _C_UINT :
   case _C_ULNG :
   case _C_ULNG_LNG :
      return( JS_NewFloat64( ctx, (double) (uintptr_t) rval));

   default :
      return( JS_UNDEFINED);
   }
}


static JSValue   mulle_js_objc_too_few_arguments( JSContext *ctx, const char *selector)
{
   if( selector)
      return( JS_ThrowTypeError( ctx, "too few arguments for selector \"%s\"",
                                 selector));
   return( JS_ThrowTypeError( ctx, "too few arguments for method"));
}


/*
 * The dispatch itself, independent of how it was reached.
 *
 * `args` is the plain argument list -- one entry per method parameter -- so
 * that every entry point can share this: the `[recv a:x]` sugar hands over the
 * engine's argument area offset past the receiver with a stride of two (the
 * values interleave fragment, argument), objc_call() the tail of its arguments
 * with a stride of one, and objc() the same interleaved shape as the sugar.
 * Having them all end up here is what keeps the three spellings from drifting
 * apart.
 *
 * `args` is never copied: the GC moves values and repairs the engine's own
 * argument area, but it knows nothing about a C copy of it, so every caller
 * passes a pointer into storage the engine keeps valid for the call.
 *
 * `selector` is only used to write error messages, so it may be NULL -- which
 * is what objc_call() passes, having been given a numeric selector rather than
 * a name.
 */
static JSValue   mulle_js_objc_dispatch( JSContext *ctx, id obj, SEL sel,
                                   int nargs, JSValue *args, int stride,
                                   const char *selector)
{
   struct mulle_js_objc_temps                 temps;
   struct mulle_metaabi_reader           reader;
   struct mulle_metaabi_writer           writer;
   struct mulle_objc_signatureenumerator rover;
   struct mulle_objc_typeinfo            argInfo;
   struct mulle_objc_typeinfo            dummy;
   struct mulle_objc_typeinfo            rvalInfo;
   struct _mulle_objc_class              *cls;
   struct _mulle_objc_descriptor         *descriptor;
   struct _mulle_objc_method             *method;
   enum mulle_metaabi_param              paramKind;
   enum mulle_metaabi_param              rvalKind;
   char                                  *signature;
   mulle_objc_implementation_t           imp;
   void                                  *param;
   void                                  *rval;
   size_t                                size;
   int                                   i;

   temps.n = 0;

   /*
    * A send to nil answers nil, the same value nil is everywhere else -- the
    * receiver is not a special case, it is just nil. The second test is the
    * one that *is* special: MULLE_JS_NO_OBJECT means the receiver never became
    * an object at all, which is a failure rather than a nil, and says so.
    */
   if( obj == MULLE_JS_NO_OBJECT)
      return( JS_UNDEFINED);
   if( ! obj)
      return( JS_NULL);

   cls    = _mulle_objc_object_get_isa( obj);
   method = mulle_objc_class_defaultsearch_method( cls, sel);
   if( ! method)
   {
      /*
       * Searched on the class rather than through the universe's descriptor
       * table, which is what the mujs version did first. The universe lookup
       * needs the selector to have been registered with it, and the `[]` sugar
       * resolves one by name (mulle_objc_methodid_from_string(), which does not
       * register anything) -- so the universe route would refuse a selector
       * that only ever appeared inside a send. The class search needs the method
       * to exist, which is the thing being asked anyway.
       */
      if( selector)
         return( JS_ThrowTypeError( ctx,
                    "method with selector \"%s\" is unknown to class %s",
                    selector, _mulle_objc_class_get_name( cls)));
      return( JS_ThrowTypeError( ctx,
                 "method with selector %08x is unknown to class %s",
                 (unsigned int) (uintptr_t) sel,
                 _mulle_objc_class_get_name( cls)));
   }

   descriptor = _mulle_objc_method_get_descriptor( method);
   signature  = _mulle_objc_descriptor_get_signature( descriptor);
   paramKind  = mulle_objc_signature_get_metaabiparamtype( signature);

   param = NULL;

   if( paramKind == mulle_metaabi_param_struct)
   {
      size   = _mulle_objc_signature_sizeof_metaabistruct( signature);
      param  = alloca( size);
      writer = mulle_metaabi_writer_make( param);

      rover = mulle_objc_signature_enumerate( signature);
      {
         /* the first two entries are receiver and selector */
         _mulle_objc_signatureenumerator_next( &rover, &dummy);
         _mulle_objc_signatureenumerator_next( &rover, &dummy);

         i = 0;
         while( _mulle_objc_signatureenumerator_next( &rover, &argInfo))
         {
            /* one argument per parameter the signature declares, in order */
            if( i >= nargs)
            {
               mulle_objc_signatureenumerator_done( &rover);
               mulle_js_objc_temps_done( &temps);
               return( mulle_js_objc_too_few_arguments( ctx, selector));
            }
            if( mulle_js_objc_build_argument( ctx, &writer, &argInfo.type,
                                         args[ i * stride], &temps))
            {
               mulle_objc_signatureenumerator_done( &rover);
               mulle_js_objc_temps_done( &temps);
               return( JS_ThrowTypeError( ctx,
                          "invalid argument #%d to method %s", i, descriptor->name));
            }
            ++i;
         }
         _mulle_objc_signatureenumerator_rval( &rover, &rvalInfo);
      }
      mulle_objc_signatureenumerator_done( &rover);
   }
   else
   {
      /* at most one argument, and it is void * sized */
      rover = mulle_objc_signature_enumerate( signature);
      _mulle_objc_signatureenumerator_next( &rover, &dummy);
      _mulle_objc_signatureenumerator_next( &rover, &dummy);
      if( paramKind == mulle_metaabi_param_void_pointer)
      {
         /*
          * The value goes into the void * sized `param` itself, not into a
          * MetaABI struct. `writer` has to be made over a local pointer for
          * that: build_argument() writes through it (mulle_metaabi_push_*
          * expands to `ap.p = ...`), so writing into the caller's `param`
          * would be a write through an uninitialised pointer, and after the
          * call the local is what `param` has to become.
          */
         void   *vparam;

         _mulle_objc_signatureenumerator_next( &rover, &argInfo);
         if( ! nargs)
         {
            mulle_objc_signatureenumerator_done( &rover);
            mulle_js_objc_temps_done( &temps);
            return( mulle_js_objc_too_few_arguments( ctx, selector));
         }

         vparam = NULL;
         writer = mulle_metaabi_writer_make( &vparam);
         if( mulle_js_objc_build_argument( ctx, &writer, &argInfo.type, args[ 0], &temps))
         {
            mulle_objc_signatureenumerator_done( &rover);
            mulle_js_objc_temps_done( &temps);
            return( JS_ThrowTypeError( ctx, "invalid argument to method %s",
                                       descriptor->name));
         }
         param = vparam;
      }
      _mulle_objc_signatureenumerator_rval( &rover, &rvalInfo);
      mulle_objc_signatureenumerator_done( &rover);
   }

   /*
    * Call the implementation directly rather than through MulleObjCIMPCall().
    * A mulle-objc implementation already takes (object, selector, param), which
    * is the MetaABI convention this code built `param` for; going through IMP
    * would mean casting between two different function types, and the metaabi
    * signature is the one that matches.
    */
   imp  = _mulle_objc_method_get_implementation( method);
   rval = (*imp)( obj, sel, param);

   rvalKind = mulle_objc_signature_get_metaabireturntype( signature);

   {
      JSValue   result;

      switch( rvalKind)
      {
      case mulle_metaabi_param_struct :
         /* the callee wrote the struct into the buffer the caller provided,
            which is `param`, not `rval` */
         reader = mulle_metaabi_reader_make( param);
         result = mulle_js_objc_value_from_metaabi( ctx, rvalInfo.type, &reader);
         break;

      case mulle_metaabi_param_void_pointer :
         result = mulle_js_objc_value_from_voidptr( ctx, rvalInfo.type, rval);
         break;

      default :
         result = JS_UNDEFINED;
         break;
      }

      /* the copies made for char * arguments have been consumed by the call */
      mulle_js_objc_temps_done( &temps);
      return( result);
   }
}


/*
 * The class-lookup hook: the receiver of a message send that is written as a
 * bare name and is not a variable.
 *
 * `[Foo bar]` writes the receiver as a name, and in Objective-C that name is
 * very often a class. The engine asks this hook -- through
 * JS_SetObjCClassLookupFunc, once per send -- rather than having the bridge
 * install a global per class:
 *
 *   - a class needs no global of its own, so attaching the bridge does not put
 *     the whole universe into the global object;
 *   - a class that appears after the context was created (a bundle is loaded,
 *     a class is registered at runtime) is found like any other, because the
 *     name is resolved at the send and not once at startup;
 *   - JavaScript keeps its own namespace. The engine only asks about a name
 *     that is not a variable, which is the same precedence the installed
 *     globals had (they never overwrote an existing name);
 *   - a name that is no class at all is an error that says so, instead of a
 *     receiver that was silently not a class.
 *
 * The value returned is a userdata holding the Class pointer, the same value
 * objc_get_class() yields, so `[Foo bar]` and `objc( objc_get_class( "Foo"),
 * "bar")` reach the same dispatch. `name` is only valid for the duration of
 * the call, so the error message is written here rather than by the caller --
 * callers free their copy of the name on the way out.
 */
static JSValue   mulle_js_objc_class_lookup( JSContext *ctx, const char *name,
                                        void *opaque)
{
   Class   cls;

   (void) opaque;

   cls = MulleObjCLookupClassByNameUTF8String( (char *) name);
   if( ! cls)
      return( JS_ThrowTypeError( ctx, "unknown class \"%s\"", name));

   return( mulle_js_objc_value_from_object_userdata( ctx, cls));
}


/*
 * The words a method body may write as a type.
 *
 * This is a question about the *grammar* -- the engine asks it
 * (JS_SetObjCTypeNameFunc) before it reads a local declaration, because
 * `Foo *bar;` and `a * b;` are the same three tokens to a grammar that has no
 * types in it -- so what belongs here is exactly those names that introduce a
 * declaration, and nothing about how wide they are. The encodings stay where
 * they are: mulle_js_objc_build_argument() and its opposite are what these
 * names become at a call.
 *
 * The scalar typedefs of the Foundation this bridge already links are in,
 * because a method body is written with them, and so is NSRange -- the struct a
 * method body keeps writing. A value of a struct is carried like any other,
 * as a JavaScript array, through the same MetaABI path everywhere else
 * (mulle_js_objc_value_from_metaabi()), and a declaration's type is parsed and
 * not obeyed, so a struct name here costs no more than a scalar one.
 *
 * Deliberately out:
 *
 *   - a struct name this bridge does not know: NSRange above is the only struct
 *     this tree has, and the runtime keeps a registry of *classes* and none of
 *     structs, so a framework's own struct cannot be answered here;
 *   - `static`, because the lifetime of a JavaScript variable is the call and a
 *     static local's is not, so accepting it would be a quiet lie; `volatile`
 *     and `register` are in because they cost nothing but parse, and `const` is
 *     not here at all -- it is a JavaScript keyword, so it never arrives as an
 *     identifier and the engine recognises it itself as a qualifier;
 *   - the framework typedefs that are neither, which an app knows and this does
 *     not: `instancetype` is `id` in disguise, and `id` is a keyword the engine
 *     itself already has.
 */
static char   *mulle_js_objc_type_names[] =
{
   "void", "char", "short", "int", "long", "float", "double", "signed",
   "unsigned", "_Bool", "BOOL", "id", "Class", "SEL",
   "volatile", "register",
   "NSInteger", "NSUInteger", "CGFloat", "NSTimeInterval",
   "NSRange",
   NULL
};


/*
 * Is this name a type name?
 *
 * The words above, plus every class the runtime has -- a class name *is* a type
 * name in Objective-C, the same way it is a receiver, and the answer is
 * authoritative for a class that was loaded after the context was created.
 *
 * A plain lookup, not a class: no wrapper is built, nothing is created, and the
 * answer cannot fail, which is what the engine's hook wants -- it is asked
 * while parsing, about a name, and a name is a type or it is not.
 */
static int   mulle_js_objc_is_type_name( JSContext *ctx, const char *name,
                                         void *opaque)
{
   int   i;

   (void) ctx;
   (void) opaque;

   for( i = 0; mulle_js_objc_type_names[ i]; i++)
      if( ! strcmp( name, mulle_js_objc_type_names[ i]))
         return( 1);

   return( MulleObjCLookupClassByNameUTF8String( (char *) name) != Nil);
}


/*
 * objc_get_class( "Foo") -- look up a class by name and wrap it.
 *
 * Registered at runtime rather than declared in the standard library, which is
 * what JS_NewCFunction() is for: the bridge keeps its host functions here, and
 * the library only has to declare the two wrapper classes.
 */
static JSValue   mulle_js_objc_get_class( JSContext *ctx, JSValue *this_val,
                                    int argc, JSValue *argv)
{
   JSGCRef       name_ref;
   JSValue       result;
   char          *c;
   char          stack_buf[ 256];
   struct mulle_js_objc_temps   temps;

   (void) this_val;

   if( argc < 1)
      return( JS_ThrowTypeError( ctx, "objc_get_class() needs a class name"));

   temps.n = 0;

   JS_AddGCRef( ctx, &name_ref);
   name_ref.val = argv[ 0];
   c = mulle_js_objc_copy_cstring( ctx, name_ref.val, stack_buf, sizeof( stack_buf),
                              &temps);
   if( ! c)
   {
      JS_DeleteGCRef( ctx, &name_ref);
      return( JS_EXCEPTION);
   }

   /* the copy has to outlive the lookup: the hook writes the error message
      while `c` is still there, and temps_done() frees it */
   result = mulle_js_objc_class_lookup( ctx, c, NULL);
   mulle_js_objc_temps_done( &temps);
   JS_DeleteGCRef( ctx, &name_ref);
   return( result);
}


/*
 * The message-send hook, for `[recv a:x]`.
 *
 * This is mulle_js_objc_call() reshaped for JS_SetObjCSendFunc(). The engine
 * has already assembled the selector and hands over the raw argument list, so
 * where the mujs version read a selector number off the stack and then joined
 * the fragments itself, this one resolves the selector by name and passes every
 * second value on.
 *
 * The selector comes from mulle_objc_methodid_from_string() rather than from
 * mulle_objc_..._create_...: a send must not add selectors to the runtime, and
 * an unknown one is an error the caller gets to see.
 */
static JSValue   mulle_js_objc_send( JSContext *ctx, JSValue *this_val,
                                const char *selector, int argc, JSValue *argv,
                                void *opaque)
{
   id   obj;

   (void) opaque;

   obj = MULLE_JS_NO_OBJECT;
   if( JS_GetClassID( ctx, *this_val) == MULLE_JS_ID_USERDATA_CLASS)
      obj = (id) JS_GetOpaque( ctx, *this_val);
   if( ! obj || obj == MULLE_JS_NO_OBJECT)
   {
      /*
       * Not an Objective-C object. A nil receiver is nil and answers nil, the
       * same value nil has everywhere else -- the engine hands a null or
       * undefined receiver over as `this` (see objc_get_field2) precisely so
       * that a send to nil can be answered rather than refused. Anything else
       * that is not an object is unresolved, and undefined says so.
       */
      if( JS_IsNull( *this_val) || JS_IsUndefined( *this_val))
         return( JS_NULL);
      return( JS_UNDEFINED);
   }

   return( mulle_js_objc_dispatch( ctx, obj,
                              mulle_objc_methodid_from_string( (char *) selector),
                              argc / 2, argv + 1, 2, selector));
}


/*
 * objc_call( receiver, selectorNumber, ...) -- the explicit interface.
 *
 * `receiver` is anything that converts to an Objective-C object, a class being
 * the usual one, and `selectorNumber` comes from objc_register_selector().
 * There is no selector name to report, which is the only reason this needs a
 * dispatch call of its own instead of a join like objc().
 */
static JSValue   mulle_js_objc_call( JSContext *ctx, JSValue *this_val,
                                int argc, JSValue *argv)
{
   struct mulle_js_objc_temps   temps;
   id                      obj;
   int                     sel;

   (void) this_val;

   if( argc < 2)
      return( JS_ThrowTypeError( ctx,
                 "objc_call() needs a receiver and a selector"));

   temps.n = 0;
   obj     = mulle_js_objc_object_from_value( ctx, argv[ 0], &temps, 1);
   /* the receiver's string copies were consumed when the object was made */
   mulle_js_objc_temps_done( &temps);

   if( obj == MULLE_JS_NO_OBJECT)
      return( JS_ThrowTypeError( ctx,
                 "objc_call(): the receiver is not an Objective-C object"));

   if( JS_ToInt32( ctx, &sel, argv[ 1]))
      return( JS_EXCEPTION);

   return( mulle_js_objc_dispatch( ctx, obj, (SEL) (intptr_t) (unsigned int) sel,
                              argc - 2, argv + 2, 1, NULL));
}


/*
 * objc_register_selector( "a:b:") -- the selector's number, for objc_call().
 *
 * Created rather than merely looked up: this is the explicit interface, so a
 * program that names a selector here means to make it usable, and a compiled
 * call site wants it registered before it asks for it.
 */
static JSValue   mulle_js_objc_register_selector( JSContext *ctx, JSValue *this_val,
                                            int argc, JSValue *argv)
{
   struct mulle_js_objc_temps   temps;
   SEL                     sel;
   char                    *c;
   char                    stack_buf[ 256];

   (void) this_val;

   if( argc < 1)
      return( JS_ThrowTypeError( ctx,
                 "objc_register_selector() needs a selector name"));

   temps.n = 0;
   c       = mulle_js_objc_copy_cstring( ctx, argv[ 0], stack_buf, sizeof( stack_buf),
                                    &temps);
   if( ! c)
      return( JS_EXCEPTION);

   sel = MulleObjCCreateSelectorUTF8String( c);
   mulle_js_objc_temps_done( &temps);

   return( JS_NewInt32( ctx, (int32_t) (intptr_t) sel));
}


/*
 * objc( receiver, "a:", 1, "b:", 2) -- the spelled-out interface.
 *
 * Same wire format as the `[]` sugar: selector fragments interleaved with their
 * arguments, each fragment carrying its own colon. That is deliberate -- one
 * host implementation reads both -- so the join here is the join the engine's
 * own hook relies on.
 *
 * A string receiver is ambiguous: it can be a class name, as in
 * objc( 'NSString', 'string') or a value, as in objc( s, 'length') where s is
 * an autoboxed NSString. Only a string that names an existing class is treated
 * as one; anything else stays a value. Use objc_get_class() when that ambiguity
 * matters.
 */
static JSValue   mulle_js_objc_eval( JSContext *ctx, JSValue *this_val,
                                int argc, JSValue *argv)
{
   struct mulle_js_objc_temps   temps;
   JSCStringBuf            scratch;
   char                    stack_buf[ 256];
   char                    sel_buf[ 512];
   const char              *name;
   char                    *c;
   Class                   cls;
   id                      obj;
   JSValue                 rval;
   SEL                     sel;
   size_t                  frag_len;
   size_t                  sel_len;
   int                     i;
   int                     nargs;

   (void) this_val;

   if( argc < 2)
      return( JS_ThrowTypeError( ctx,
                 "objc() needs a receiver and a selector"));

   temps.n = 0;

   /*
    * Join the selector first. A fragment carries a colon exactly when it takes
    * an argument, so the fragments are the even offsets from 1 and the
    * arguments the odd ones -- and the argument count follows from where the
    * join stopped.
    */
   sel_len = 0;
   i       = 1;
   while( i < argc)
   {
      int   takes_argument;

      if( ! JS_IsString( ctx, argv[ i]))
         break;

      name = JS_ToCStringLen( ctx, &frag_len, argv[ i], &scratch);
      if( ! name)
      {
         mulle_js_objc_temps_done( &temps);
         return( JS_EXCEPTION);
      }

      /* both decided and copied before the next call into the engine: name
         points into a JS string, which the compacting GC may move */
      takes_argument = frag_len && name[ frag_len - 1] == ':';
      if( sel_len + frag_len + 1 > sizeof( sel_buf))
      {
         mulle_js_objc_temps_done( &temps);
         return( JS_ThrowTypeError( ctx, "selector is too long for objc()"));
      }
      memcpy( sel_buf + sel_len, name, frag_len);
      sel_len          += frag_len;
      sel_buf[ sel_len] = 0;

      ++i;
      if( ! takes_argument)
         break;
      if( i >= argc)
      {
         mulle_js_objc_temps_done( &temps);
         return( JS_ThrowTypeError( ctx,
                    "missing argument for selector \"%s\"", sel_buf));
      }
      ++i;
   }
   nargs = (i - 1) / 2;

   obj = MULLE_JS_NO_OBJECT;
   if( JS_IsString( ctx, argv[ 0]))
   {
      c = mulle_js_objc_copy_cstring( ctx, argv[ 0], stack_buf, sizeof( stack_buf),
                                 &temps);
      if( ! c)
      {
         mulle_js_objc_temps_done( &temps);
         return( JS_EXCEPTION);
      }
      cls = MulleObjCLookupClassByNameUTF8String( c);
      if( cls)
         obj = cls;
   }

   if( obj == MULLE_JS_NO_OBJECT)
      obj = mulle_js_objc_object_from_value( ctx, argv[ 0], &temps, 1);

   if( obj == MULLE_JS_NO_OBJECT)
   {
      mulle_js_objc_temps_done( &temps);
      return( JS_ThrowTypeError( ctx,
                 "objc(): the receiver is not an Objective-C object"));
   }

   sel  = mulle_objc_methodid_from_string( sel_buf);
   rval = mulle_js_objc_dispatch( ctx, obj, sel, nargs, argv + 2, 2, sel_buf);

   mulle_js_objc_temps_done( &temps);
   return( rval);
}


/*
 * ---------------------------------------------------------------------------
 * Objective-C methods implemented in JavaScript
 * ---------------------------------------------------------------------------
 *
 * The other direction of the bridge: a JavaScript function standing in for an
 * Objective-C method, so that `[greeter sayHello:@"x"]` -- a compiled call
 * site -- ends up in the interpreter.
 *
 * What makes it cheap is the MetaABI. Every mulle-objc implementation has the
 * same shape,
 *
 *    void   *(*)( void *self, mulle_objc_methodid_t _cmd, void *_param)
 *
 * so one C function is a valid implementation for *every* JavaScript method.
 * It converts _param into JavaScript values according to the method's
 * signature, calls the function and converts the result back -- which is the
 * argument conversion of mulle_js_objc_dispatch() read backwards, and so reuses it
 * instead of duplicating it.
 *
 * The class is then given a one method methodlist whose implementation is that
 * trampoline, which (mulle_objc_class_add_methodlist()) also invalidates the
 * class caches. There is no patching of anything: compiled methods stay
 * compiled, the added ones are found by the ordinary method search, and a send
 * that has already been resolved costs what any other send costs.
 *
 * The trampoline is handed (object, selector, _param) and nothing else, so it
 * has no direct way to reach the interpreter the function belongs to. That is
 * what the table below is for: it is keyed by what the runtime does hand over,
 * and it is also where the function is kept alive.
 */


/*
 * One JavaScript function that stands in for one Objective-C method.
 *
 * `function` is a GC reference rather than a plain JSValue: the collector
 * compacts, so a value kept in C memory has to be registered or it goes stale
 * as soon as anything allocates.
 *
 * Entries are only appended -- never moved and never removed. A JSGCRef keeps
 * a pointer into the engine's list of them, so a relocation of a rooted entry,
 * or a removal that shifted the entries behind it, would corrupt that list.
 * Removal therefore means emptying an entry in place: `ctx` becomes NULL,
 * which is what makes it unusable, and registering the same class and selector
 * again reuses the slot.
 *
 * That is why the entries live in blocks that are allocated once and never
 * touched again, rather than in a table that grows. A growth by realloc() moves
 * the entries -- and the engine was told the address of every one of them. It
 * was measured: the twelfth registration, which is the first that had to grow
 * past the initial eight, segfaulted at teardown, and everything smaller than
 * that had hidden it since the table was written.
 *
 * `is_meta` is part of the key, not decoration: an infraclass and its metaclass
 * report the same classid, so (universe, classid, methodid) names `+foo` and
 * `-foo` with one key and registering both would hand one of them the other's
 * function. The class *kind* is what tells them apart, and it is read off the
 * class the dispatch found the method on -- see the trampoline.
 */
struct mulle_js_objc_method
{
   struct _mulle_objc_universe   *universe;
   JSContext                     *ctx;
   mulle_objc_classid_t          classid;
   int                           is_meta;
   mulle_objc_methodid_t         methodid;
   JSGCRef                       function;
};


/*
 * How many entries one block holds. The newest block is at the head of the
 * list, so a lookup walks from the most recently started one -- the same order
 * the runtime searches its methodlists in.
 *
 * A block is never filled in again after it is left: once `n_entries` reached
 * the end of it, the next registration starts a new one. Growing the last block
 * instead would need a realloc(), which is the thing that must not happen here.
 */
#define MULLE_JS_METHOD_BLOCK   8

struct mulle_js_objc_methodblock
{
   struct mulle_js_objc_methodblock   *next;
   unsigned int                       n_entries;
   struct mulle_js_objc_method        entries[ MULLE_JS_METHOD_BLOCK];
};


static struct mulle_js_objc_methodblock   *mulle_js_objc_method_blocks;


/*
 * The entry for (class, selector), or NULL.
 *
 * `usable` asks for a live interpreter. The trampoline cannot do anything with
 * an entry whose context is gone and has to say so rather than dereference it;
 * the registration path, which is allowed to revive such an entry, asks for
 * any entry at all.
 */
static struct mulle_js_objc_method   *
   mulle_js_objc_method_find( struct _mulle_objc_universe *universe,
                         mulle_objc_classid_t classid,
                         int is_meta,
                         mulle_objc_methodid_t methodid,
                         int usable)
{
   struct mulle_js_objc_methodblock   *block;
   struct mulle_js_objc_method        *p;
   unsigned int                       i;

   for( block = mulle_js_objc_method_blocks; block; block = block->next)
   {
      for( i = 0; i < block->n_entries; i++)
      {
         p = &block->entries[ i];

         if( p->universe != universe)
            continue;
         if( p->classid != classid)
            continue;
         if( p->is_meta != is_meta)
            continue;
         if( p->methodid != methodid)
            continue;

         if( usable && ! p->ctx)
            return( NULL);
         return( p);
      }
   }
   return( NULL);
}


/*
 * A slot for a new entry, or NULL if there is no memory for another block.
 *
 * The block is not zeroed: the caller fills in every field, and `function` is
 * registered with JS_AddGCRef(), which is what makes the slot's address the
 * engine's business. Nothing here may move afterwards.
 */
static struct mulle_js_objc_method   *mulle_js_objc_method_new_entry( void)
{
   struct mulle_js_objc_methodblock   *block;

   block = mulle_js_objc_method_blocks;
   if( ! block || block->n_entries >= MULLE_JS_METHOD_BLOCK)
   {
      block = malloc( sizeof( struct mulle_js_objc_methodblock));
      if( ! block)
         return( NULL);

      block->next                 = mulle_js_objc_method_blocks;
      block->n_entries            = 0;
      mulle_js_objc_method_blocks = block;
   }
   return( &block->entries[ block->n_entries++]);
}


/*
 * The arguments of one JavaScript method call, rooted while they are built.
 *
 * They cannot be collected in a plain C array and pushed afterwards: building
 * the next argument allocates, and the collector moves what it finds, so an
 * argument that is not registered is stale by the time the call happens.
 */
struct mulle_js_objc_methodargs
{
   JSGCRef   args[ MULLE_JS_MAX_ARGS];
   int       n;
};


static void   mulle_js_objc_methodargs_done( JSContext *ctx,
                                        struct mulle_js_objc_methodargs *args)
{
   while( args->n)
      JS_DeleteGCRef( ctx, &args->args[ --args->n]);
}


/*
 * The implementation of every JavaScript method: MetaABI in, JavaScript run,
 * MetaABI out.
 *
 * An error here has nowhere to go. A JavaScript exception cannot be thrown at
 * an Objective-C caller, and the experiment this came from aborted -- which is
 * not something a library may do. So a failure is reported and the caller gets
 * a zeroed return value (nil, 0, an empty struct); the alternative is a broken
 * JavaScript method taking the process down.
 */
static void   *mulle_js_objc_method_trampoline( void *self,
                                           mulle_objc_methodid_t _cmd,
                                           void *_param)
{
   auto struct mulle_js_objc_methodargs           args;
   JSGCRef                                   receiver_ref;
   JSGCRef                                   rval_ref;
   JSValue                                   rval;
   JSValue                                   value;
   struct mulle_js_objc_method                    *entry;
   struct mulle_metaabi_reader               reader;
   struct mulle_metaabi_writer               writer;
   struct mulle_objc_signatureenumerator     rover;
   struct mulle_objc_typeinfo                info;
   struct mulle_objc_typeinfo                rvalInfo;
   struct _mulle_objc_universe               *universe;
   struct _mulle_objc_searcharguments        search;
   struct _mulle_objc_searchresult           searchresult;
   struct _mulle_objc_class                  *isa;
   struct _mulle_objc_descriptor             *descriptor;
   struct _mulle_objc_method                 *method;
   enum mulle_metaabi_param                  paramKind;
   enum mulle_metaabi_param                  rvalKind;
   struct mulle_js_objc_temps                     temps;
   JSContext                                 *ctx;
   char                                      *signature;
   unsigned int                              inheritance;
   void                                      *result;
   void                                      *vparam;
   int                                       i;

   isa      = _mulle_objc_object_get_isa( self);
   universe = mulle_objc_object_get_universe( self);

   /*
    * The entry is keyed by the class the *dispatch* found the method on, and
    * this is the search that says which class that was. It is the search a send
    * does -- default arguments, the class's own inheritance scheme -- so the
    * class it names is the class whose methodlist was picked, which is the
    * class the method was registered on: a superclass, when the method was
    * registered there and inherited here. That is also why the kind comes from
    * this class and not from isa: a class send is answered by the metaclass and
    * is_meta has to say so.
    */
   search      = mulle_objc_searcharguments_make_default( _cmd);
   inheritance = _mulle_objc_class_get_inheritance( isa);
   method      = mulle_objc_class_search_method( isa, &search, inheritance,
                                                 &searchresult);

   entry = NULL;
   if( method)
      entry = mulle_js_objc_method_find( universe,
                                    _mulle_objc_class_get_classid( searchresult.class),
                                    _mulle_objc_class_is_metaclass( searchresult.class),
                                    _cmd, 1);

   if( ! entry || ! method)
   {
      /*
       * Reachable when the interpreter that defined the method is gone: the
       * runtime has no way to take a method back, so the method stays and the
       * call lands here.
       */
      mulle_printf( "MulleJS: no JavaScript function for %s\n",
                    method ? _mulle_objc_method_get_name( method)
                           : "a method");
      return( NULL);
   }

   ctx        = entry->ctx;
   descriptor = _mulle_objc_method_get_descriptor( method);
   signature  = _mulle_objc_descriptor_get_signature( descriptor);
   paramKind  = mulle_objc_signature_get_metaabiparamtype( signature);
   rvalKind   = mulle_objc_signature_get_metaabireturntype( signature);

   temps.n = 0;
   args.n  = 0;
   result  = NULL;

   JS_AddGCRef( ctx, &receiver_ref);
   JS_AddGCRef( ctx, &rval_ref);
   receiver_ref.val = JS_UNDEFINED;
   rval_ref.val     = JS_UNDEFINED;

   /*
    * Gather the arguments out of _param. A MetaABI struct is walked with a
    * reader; for a void * sized parameter the pointer *is* the value, which is
    * what mulle_js_objc_value_from_voidptr() reads.
    */
   reader = mulle_metaabi_reader_make( _param);

   rover = mulle_objc_signature_enumerate( signature);
   {
      /* the first two entries are receiver and selector */
      _mulle_objc_signatureenumerator_next( &rover, &info);
      _mulle_objc_signatureenumerator_next( &rover, &info);

      while( _mulle_objc_signatureenumerator_next( &rover, &info))
      {
         if( args.n >= MULLE_JS_MAX_ARGS)
         {
            mulle_objc_signatureenumerator_done( &rover);
            mulle_printf( "MulleJS: %s has too many arguments\n",
                          _mulle_objc_method_get_name( method));
            goto cleanup;
         }

         /* registered before it exists, so that nothing below can leave a
            reference to a value that was never made */
         args.args[ args.n].val = JS_UNDEFINED;
         JS_AddGCRef( ctx, &args.args[ args.n]);
         ++args.n;

         if( paramKind == mulle_metaabi_param_struct)
            value = mulle_js_objc_value_from_metaabi( ctx, info.type, &reader);
         else
            value = mulle_js_objc_value_from_voidptr( ctx, info.type, _param);

         if( JS_IsException( value))
         {
            mulle_objc_signatureenumerator_done( &rover);
            mulle_printf( "MulleJS: cannot convert argument %d of %s\n",
                          args.n, _mulle_objc_method_get_name( method));
            goto cleanup;
         }
         args.args[ args.n - 1].val = value;
      }
      _mulle_objc_signatureenumerator_rval( &rover, &rvalInfo);
   }
   mulle_objc_signatureenumerator_done( &rover);

   /*
    * The receiver as the bridge wraps objects everywhere else, so that `this`
    * is an Objective-C object to JavaScript: it can be sent to with objc() and
    * answers isa queries.
    */
   receiver_ref.val = mulle_js_objc_value_from_object_userdata( ctx, self);
   if( JS_IsException( receiver_ref.val))
   {
      mulle_printf( "MulleJS: cannot wrap the receiver of %s\n",
                    _mulle_objc_method_get_name( method));
      goto cleanup;
   }

   if( JS_StackCheck( ctx, (uint32_t) args.n + 2))
   {
      mulle_printf( "MulleJS: not enough stack for %s\n",
                    _mulle_objc_method_get_name( method));
      goto cleanup;
   }

   /* the engine's calling convention: the arguments last to first, then the
      function, then the this value (JS_Call() pops them again) */
   for( i = args.n; i--; )
      JS_PushArg( ctx, args.args[ i].val);
   JS_PushArg( ctx, entry->function.val);
   JS_PushArg( ctx, receiver_ref.val);

   rval = JS_Call( ctx, args.n);
   if( JS_IsException( rval))
   {
      JSValue        exception;
      JSCStringBuf   buf;
      const char     *s;

      exception = JS_GetException( ctx);
      s         = JS_ToCString( ctx, exception, &buf);
      mulle_printf( "MulleJS: %s in %s\n",
                    s ? s : "a JavaScript error",
                    _mulle_objc_method_get_name( method));
      goto cleanup;
   }
   rval_ref.val = rval;

   /*
    * The return value in the shape the caller expects. A struct return is
    * written into the caller's _param block -- the MetaABI convention the other
    * direction already relies on -- which is why every argument had to be read
    * out of that block before this point.
    */
   switch( rvalKind)
   {
   case mulle_metaabi_param_void :
      break;

   case mulle_metaabi_param_void_pointer :
      vparam = NULL;
      writer = mulle_metaabi_writer_make( &vparam);
      if( mulle_js_objc_build_argument( ctx, &writer, &rvalInfo.type,
                                   rval_ref.val, &temps))
      {
         mulle_printf( "MulleJS: cannot convert the return value of %s\n",
                       _mulle_objc_method_get_name( method));
         goto cleanup;
      }
      result = vparam;
      break;

   case mulle_metaabi_param_struct :
      writer = mulle_metaabi_writer_make( _param);
      if( mulle_js_objc_build_argument( ctx, &writer, &rvalInfo.type,
                                   rval_ref.val, &temps))
      {
         mulle_printf( "MulleJS: cannot convert the return value of %s\n",
                       _mulle_objc_method_get_name( method));
         goto cleanup;
      }
      result = _param;
      break;

   default :
      break;
   }

cleanup:
   /* the copies made for char * arguments have been consumed by the call, and
      every reference into the engine has to go again -- except the one in the
      table, which is the point of keeping the function there */
   mulle_js_objc_temps_done( &temps);
   mulle_js_objc_methodargs_done( ctx, &args);
   JS_DeleteGCRef( ctx, &rval_ref);
   JS_DeleteGCRef( ctx, &receiver_ref);
   return( result);
}


/*
 * Forget the functions registered for an interpreter.
 *
 * The engine is going away, so the references into it have to go first. The
 * methods stay on their classes -- the runtime has no way to take a method back
 * -- so a call after this reaches the trampoline, finds nothing and reports it.
 * That is the lifetime rule of the feature: a JavaScript method may not outlive
 * the interpreter that defined it, and this turns the end of the interpreter
 * into a message instead of a dangling pointer.
 */
static void   mulle_js_objc_uninit( JSContext *ctx)
{
   struct mulle_js_objc_methodblock   *block;
   struct mulle_js_objc_method        *p;
   unsigned int                       i;

   for( block = mulle_js_objc_method_blocks; block; block = block->next)
   {
      for( i = 0; i < block->n_entries; i++)
      {
         p = &block->entries[ i];
         if( p->ctx != ctx)
            continue;

         JS_DeleteGCRef( ctx, &p->function);
         p->function.val = JS_UNDEFINED;
         p->ctx          = NULL;
      }
   }
}


/*
 * Whether two signatures say the same thing, as far as text can tell.
 *
 * The compiled form carries something a hand-written signature never has: the
 * ABI offset and size of every argument, which is how mulle-clang writes it.
 * -[Adder add:to:] is "i24@0:8i16i20", and the "i@:ii" a script would write for
 * it is the same signature with those numbers dropped. Comparing the two as
 * strings would therefore call every takeover a mistake, so the digits are
 * dropped from both sides before comparing.
 *
 * The comparison is a smoke test, not a proof: a digit inside an array, struct
 * or bitfield encoding is part of the type, and dropping it there can make two
 * different signatures look alike. That is the harmless direction -- the
 * runtime's signature is the one that gets used either way, so the worst this
 * misses is the report of a stated signature that would have been ignored
 * anyway.
 */
static int   mulle_js_objc_signature_matches( char *a, char *b)
{
   for( ;;)
   {
      if( *a >= '0' && *a <= '9')
      {
         ++a;
         continue;
      }
      if( *b >= '0' && *b <= '9')
      {
         ++b;
         continue;
      }
      if( *a != *b)
         return( 0);
      if( ! *a)
         return( 1);
      ++a;
      ++b;
   }
}


/*
 * objc_add_method( class, selector, signature, function) -- the interface.
 *
 * The selector carries the method's sign: "+add:to:" is a class method and
 * "add:to:" an instance method. That is how the source writes a method too, so
 * there is one spelling for it and not two, and a loaded file can hand over its
 * own. The sign is dropped before the selector is hashed; a '+' or '-' anywhere
 * else in a selector is part of its name.
 *
 * The signature may be null, and for a method that is already compiled it is
 * better left out: the runtime knows it, this one would be a copy of what the
 * compiler already decided, and a copy can disagree. A *new* method has no
 * signature anywhere but here, so there it is still required. When one is given
 * for a method that exists, it is checked against the runtime's and then
 * dropped: the runtime's signature is the one that is used, because the method
 * keeps the shape its callers were compiled against. A signature that does not
 * agree is an error rather than something to shrug at, since it means the
 * script is wrong about the method it is replacing -- see
 * mulle_js_objc_signature_matches() for what "agree" can mean here.
 *
 * Registering a class/selector pair twice replaces the function instead of
 * adding a second methodlist: there is no "remove method" in the runtime, and
 * the trampoline reads the function out of the table, so the replacement is the
 * one that takes effect. The signature of the first registration is the one the
 * method was created with, and asking for another one here is that error.
 */
static JSValue   mulle_js_objc_add_method( JSContext *ctx, JSValue *this_val,
                                      int argc, JSValue *argv)
{
   struct mulle_js_objc_method           *entry;
   struct _mulle_objc_methodlist    *list;
   struct _mulle_objc_method        *method;
   struct _mulle_objc_method        *compiled;
   struct _mulle_objc_searcharguments    search;
   struct _mulle_objc_searchresult       searchresult;
   struct _mulle_objc_universe      *universe;
   struct _mulle_objc_infraclass    *infra;
   struct _mulle_objc_class         *cls;
   struct _mulle_objc_class         *target;
   mulle_objc_classid_t             classid;
   mulle_objc_methodid_t            methodid;
   JSGCRef                          class_ref;
   JSGCRef                          selector_ref;
   JSGCRef                          signature_ref;
   struct mulle_js_objc_temps            temps;
   char                             class_buf[ 256];
   char                             selector_buf[ 256];
   char                             signature_buf[ 256];
   char                             *classname;
   char                             *selectorname;
   char                             *signature;
   char                             *runtimesignature;
   int                              is_meta;
   int                              has_signature;

   (void) this_val;

   if( argc < 4)
      return( JS_ThrowTypeError( ctx,
                 "objc_add_method() needs a class, a selector, a signature "
                 "(null for a compiled method) and a function"));

   if( ! JS_IsFunction( ctx, argv[ 3]))
      return( JS_ThrowTypeError( ctx,
                 "objc_add_method(): argument #4 is not a function"));

   temps.n = 0;

   /* the three names are copied before anything else allocates: they point
      into JS strings, which the compacting collector may move */
   JS_AddGCRef( ctx, &class_ref);
   JS_AddGCRef( ctx, &selector_ref);
   JS_AddGCRef( ctx, &signature_ref);
   class_ref.val     = argv[ 0];
   selector_ref.val  = argv[ 1];
   signature_ref.val = argv[ 2];

   classname = mulle_js_objc_copy_cstring( ctx, class_ref.val, class_buf,
                                      sizeof( class_buf), &temps);
   selectorname = mulle_js_objc_copy_cstring( ctx, selector_ref.val, selector_buf,
                                         sizeof( selector_buf), &temps);

   /* a signature that is not there is not an error yet: a method that is
      already compiled brings its own */
   has_signature = ! (JS_IsNull( argv[ 2]) || JS_IsUndefined( argv[ 2]));
   signature     = NULL;
   if( has_signature)
      signature = mulle_js_objc_copy_cstring( ctx, signature_ref.val, signature_buf,
                                         sizeof( signature_buf), &temps);
   if( ! classname || ! selectorname || (has_signature && ! signature))
      goto fail;

   /* '+' in front of the selector is a class method, '-' is an instance method
      spelled out, neither is part of the name */
   is_meta = (selectorname[ 0] == '+');
   if( selectorname[ 0] == '+' || selectorname[ 0] == '-')
      ++selectorname;

   infra = MulleObjCLookupClassByNameUTF8String( classname);
   if( ! infra)
   {
      JS_ThrowTypeError( ctx, "objc_add_method(): unknown class \"%s\"",
                         classname);
      goto fail;
   }

   cls    = _mulle_objc_infraclass_as_class( infra);
   target = is_meta
            ? _mulle_objc_metaclass_as_class( _mulle_objc_infraclass_get_metaclass( infra))
            : cls;

   universe = _mulle_objc_class_get_universe( cls);
   classid  = _mulle_objc_class_get_classid( cls);
   methodid = mulle_objc_methodid_from_string( selectorname);

   /*
    * What a send would find if this registration did not happen: a compiled
    * method to take over, or one added earlier -- whose signature is the one it
    * was created with, so a reload can leave the signature out too. The search
    * is over the class the methodlist goes to, because that is where a send of
    * this kind looks, and it does not run class setup, which adding a method
    * has no business doing.
    */
   search            = mulle_objc_searcharguments_make_default( methodid);
   search.initialize = 0;
   compiled          = mulle_objc_class_search_method( target, &search,
                                                       _mulle_objc_class_get_inheritance( target),
                                                       &searchresult);
   runtimesignature  = compiled
                       ? (char *) _mulle_objc_descriptor_get_signature(
                                     _mulle_objc_method_get_descriptor( compiled))
                       : NULL;

   if( ! runtimesignature)
   {
      if( ! has_signature)
      {
         JS_ThrowTypeError( ctx,
                    "objc_add_method(): %s\"%s\" is not compiled, so its "
                    "signature has to be given",
                    is_meta ? "+" : "-", selectorname);
         goto fail;
      }
   }
   else
   {
      if( has_signature && ! mulle_js_objc_signature_matches( signature, runtimesignature))
      {
         JS_ThrowTypeError( ctx,
                    "objc_add_method(): %s\"%s\" is compiled as \"%s\", "
                    "not as \"%s\"",
                    is_meta ? "+" : "-", selectorname,
                    runtimesignature, signature);
         goto fail;
      }
      /* the method keeps the signature its callers were compiled against */
      signature = runtimesignature;
   }

   entry = mulle_js_objc_method_find( universe, classid, is_meta, methodid, 0);
   if( entry)
   {
      /* replacing: a method added earlier, whose interpreter may be gone */
      if( ! entry->ctx)
      {
         entry->function.val = JS_UNDEFINED;
         JS_AddGCRef( ctx, &entry->function);
      }
      entry->ctx          = ctx;
      entry->function.val = argv[ 3];
      goto done;
   }

   /*
    * A one method methodlist, gifted to the universe: the runtime keeps it for
    * as long as the class exists, and there is no way to take it back. It also
    * invalidates the class caches, so a send that has been through here before
    * finds the trampoline now.
    *
    * `target` is the class that answers this kind of send -- the metaclass for a
    * class method, the infraclass otherwise. That is what the loader does with
    * the two method lists of a category (mulle-objc-load.c), and it is the only
    * place a send of that kind looks: a methodlist on the infraclass is invisible
    * to `[Foo bar]`.
    */
   list   = mulle_objc_universe_alloc_methodlist( universe, 1);
   method = &list->methods[ 0];

   list->n_methods              = 1;
   method->descriptor.methodid  = methodid;
   method->descriptor.name      = _mulle_objc_universe_strdup( universe,
                                                               selectorname);
   method->descriptor.signature = _mulle_objc_universe_strdup( universe,
                                                               signature);
   method->descriptor.bits      = 0;
   method->value                = (mulle_objc_implementation_t)
                                     mulle_js_objc_method_trampoline;

   if( mulle_objc_class_add_methodlist( target, list))
   {
      JS_ThrowInternalError( ctx,
                 "objc_add_method(): the runtime refused \"%s\" on \"%s\"",
                 selectorname, classname);
      goto fail;
   }

   /*
    * Only now is the function remembered. Should there be no memory for
    * another block, the method that was just added finds no function and
    * reports it -- which is what a failure of this kind should look like: the
    * runtime was already given the method and cannot be told otherwise.
    */
   entry = mulle_js_objc_method_new_entry();
   if( ! entry)
   {
      JS_ThrowOutOfMemory( ctx);
      goto fail;
   }

   entry->universe     = universe;
   entry->classid      = classid;
   entry->is_meta      = is_meta;
   entry->methodid     = methodid;
   entry->ctx          = ctx;
   entry->function.val = JS_UNDEFINED;
   JS_AddGCRef( ctx, &entry->function);
   entry->function.val = argv[ 3];

done:
   JS_DeleteGCRef( ctx, &signature_ref);
   JS_DeleteGCRef( ctx, &selector_ref);
   JS_DeleteGCRef( ctx, &class_ref);
   mulle_js_objc_temps_done( &temps);
   return( JS_UNDEFINED);

fail:
   JS_DeleteGCRef( ctx, &signature_ref);
   JS_DeleteGCRef( ctx, &selector_ref);
   JS_DeleteGCRef( ctx, &class_ref);
   mulle_js_objc_temps_done( &temps);
   return( JS_EXCEPTION);
}


/*
 * Install the bridge's globals and the send hook.
 *
 * This is mulle_js_init_objc() plus js_enable_objective_c(): the syntax has to
 * be switched on separately from installing the hook, so an embedding that does
 * not want Objective-C message sends never sees them.
 *
 * The whole host surface is registered at runtime rather than declared in the
 * standard library, which is what JS_NewCFunction() is for -- so adding one is a
 * change here and nowhere else.
 */
static void   mulle_js_objc_register_global( JSContext *ctx, JSCFunction *func,
                                       const char *name, int length)
{
   JSValue   fn;

   fn = JS_NewCFunction( ctx, func, name, length);
   if( ! JS_IsException( fn))
      JS_SetPropertyStr( ctx, JS_GetGlobalObject( ctx), name, fn);
}


/*
 * The three names Objective-C writes as words and JavaScript writes as values.
 *
 * nil is null, and that is not a convenience: a method that returns nil arrives
 * as null (mulle_js_objc_value_from_object()), and null goes back the other way
 * as nil, so `if( x == nil)` and `[nil foo]` are the same tests as their
 * compiled versions instead of being two similar-looking things that are not.
 *
 * YES and NO are true and false, which is exactly what a BOOL argument is
 * built from (mulle_js_objc_build_argument(), case _C_BOOL).
 *
 * Globals rather than engine keywords, deliberately: a word the engine reserves
 * is a word a JavaScript program may not use, and these three are constants the
 * Objective-C side publishes -- the engine has no business knowing them.
 */
static void   mulle_js_objc_register_value( JSContext *ctx, JSValue value,
                                            const char *name)
{
   JS_SetPropertyStr( ctx, JS_GetGlobalObject( ctx), name, value);
}


static void   mulle_js_objc_init( JSContext *ctx)
{
   JS_EnableObjectiveC( ctx, 1);
   JS_SetObjCSendFunc( ctx, mulle_js_objc_send, NULL);
   /* a receiver written as a bare name is usually a class: only the runtime
      knows its classes, and one may appear at any time */
   JS_SetObjCClassLookupFunc( ctx, mulle_js_objc_class_lookup, NULL);
   /* and a declaration is written with a type name, which is the classes plus
      the words a method body writes its variables with */
   JS_SetObjCTypeNameFunc( ctx, mulle_js_objc_is_type_name, NULL);

   mulle_js_objc_register_global( ctx, mulle_js_objc_get_class, "objc_get_class", 1);
   mulle_js_objc_register_global( ctx, mulle_js_objc_call, "objc_call", 2);
   mulle_js_objc_register_global( ctx, mulle_js_objc_register_selector,
                             "objc_register_selector", 1);
   mulle_js_objc_register_global( ctx, mulle_js_objc_eval, "objc", 2);
   mulle_js_objc_register_global( ctx, mulle_js_objc_add_method, "objc_add_method", 4);

   mulle_js_objc_register_value( ctx, JS_NULL, "nil");
   mulle_js_objc_register_value( ctx, JS_TRUE, "YES");
   mulle_js_objc_register_value( ctx, JS_FALSE, "NO");
}


#endif /* mulle_js_objc_call_h__ */
