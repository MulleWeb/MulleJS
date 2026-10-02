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
#include "mulle-js-objective-c.h"

#import "import-private.h"

#import <MulleObjCValueFoundation/_MulleObjCConcreteNumber.h>

#import "MulleJS.h"

#include <string.h>
#include <stdlib.h>
#include <math.h>
#include <mujs/jsi.h>

// Using the universe should be better if classes with deep inheritance and
// multiple categories are called frequently. Hard to predict though.
#define USE_UNIVERSE


#if 0
/*
   Short strings abuse the js_Value struct. By putting the type tag in the
   last byte, and using 0 as the tag for short strings, we can use the
   entire js_Value as string storage by letting the type tag serve double
   purpose as the string zero terminator.
*/
union js_Value
{
   struct {
      char pad[15];
      char type; /* type tag overlaps with final byte of shrstr */
   } t;
   union {
      char shrstr[16];
      int boolean;
      double number;
      const char *litstr;
      js_String *memstr;
      js_Object *object;
   } u;
};


extern struct js_Value *js_tovalue(js_State *J, int idx);

enum js_Type {
   JS_TSHRSTR, /* type tag doubles as string zero-terminator */
   JS_TUNDEFINED,
   JS_TNULL,
   JS_TBOOLEAN,
   JS_TNUMBER,
   JS_TLITSTR,
   JS_TMEMSTR,
   JS_TOBJECT,
};


enum js_Class {
   JS_COBJECT,
   JS_CARRAY,
   JS_CFUNCTION,
   JS_CSCRIPT, /* function created from global code */
   JS_CEVAL, /* function created from eval code */
   JS_CCFUNCTION, /* built-in function */
   JS_CERROR,
   JS_CBOOLEAN,
   JS_CNUMBER,
   JS_CSTRING,
   JS_CREGEXP,
   JS_CDATE,
   JS_CMATH,
   JS_CJSON,
   JS_CARGUMENTS,
   JS_CITERATOR,
   JS_CUSERDATA,
};


struct js_Object
{
   enum js_Class type;
   // ...
};


extern struct js_Object *js_toobject(js_State *J, int idx);
#endif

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


#define ID_TAG        MULLE_JS_ID_USERDATA_TAG
#define VOIDPTR_TAG   "void *"


// taken and modified from jsValue.c#10
static unsigned int jsV_numbertounsignedinteger(double n)
{
   if (n <= 0) return 0;
   if (isnan(n)) return 0;
   if (n > (double) UINT_MAX) return UINT_MAX;
   return (unsigned int) n;
}


static long jsV_numbertolong(double n)
{
   if (n == 0) return 0;
   if (isnan(n)) return 0;
   n = (n < 0) ? -floor(-n) : floor(n);
   if (n < (double) LONG_MIN) return LONG_MIN;
   if (n > (double) LONG_MAX) return LONG_MAX;
   return (long) n;
}


static unsigned long jsV_numbertounsignedlong(double n)
{
   if (n <= 0) return 0;
   if (isnan(n)) return 0;
   if (n > (double) ULONG_MAX) return ULONG_MAX;
   return (unsigned long) n;
}


static long long   jsV_numbertolonglong(double n)
{
   if (n == 0) return 0;
   if (isnan(n)) return 0;
   n = (n < 0) ? -floor(-n) : floor(n);
   if (n < (double) LLONG_MIN) return LLONG_MIN;
   if (n > (double) LLONG_MAX) return LLONG_MAX;
   return (long long) n;
}


static unsigned long long   jsV_numbertounsignedlonglong(double n)
{
   if (n <= 0) return 0;
   if (isnan(n)) return 0;
   if (n > (double) ULLONG_MAX) return ULLONG_MAX;
   return (unsigned long long) n;
}



struct build_ctxt
{
   struct     mulle_metaabi_writer ap;
   char       *type;
   int        idx;
   js_State   *J;
};


#define NO_OBJECT  ((id) -1)

/*
 * This functions converts javascript arguments to an Objective-C object.
 * This will wrap numbers into NSNumber for example. It will also convert
 * JS arrays into NSArray and so forth.
 */
static int   build_argument( struct build_ctxt *ctxt);

static id   get_obj_argument( js_State *J, int idx)
{
   struct build_ctxt   inferior;
   id                  obj;
   char                *s;
   int                 i, n;
   enum js_Type        type;
   enum js_Class       class;

   obj  = NO_OBJECT;
   type = js_tovalue( J, idx)->t.type;
   switch( type)
   {
   default :
      return( obj);

   case JS_TNULL :
      obj = [NSNull null];
      return( obj);

   case JS_TBOOLEAN   :
      obj = [NSNumber numberWithBool:js_toboolean( J, idx)];
      return( obj);

   case JS_TNUMBER    :
      obj = [NSNumber numberWithDouble:js_tonumber( J, idx)];
      return( obj);

   case JS_TSHRSTR    :
   case JS_TLITSTR    :
   case JS_TMEMSTR    :
      obj = [NSString stringWithUTF8String:(char *) js_tostring( J, idx)];
      return( obj);

   case JS_TOBJECT    :
      break;
   }

   //
   // JS_TOBJECT, unfortunately can be numbers, strings, booleans as well
   //
   class = js_toobject(J, idx)->type;
   switch( class)
   {
   case JS_CJSON:  /* JS_CJSON is a guess ! */
   case JS_COBJECT:
   {
      NSMutableDictionary   *dict;

      dict = [NSMutableDictionary dictionary];

      inferior.J    = J;
      inferior.idx  = -1;
      inferior.type = "@";  // we want an object

      // create NSDictionary if we can turn it into a plist
      js_pushiterator( J, idx, 1);
      while( (s = (char *) js_nextiterator( J, -1)))
      {
         inferior.ap = mulle_metaabi_writer_make( &obj);
         js_getproperty( J, idx, s);
         if( build_argument( &inferior))
            return( NO_OBJECT);
         js_pop( J, 1);

         [dict setObject:obj
                  forKey:[NSString stringWithUTF8String:s]];
      }
      js_pop( J, 1);
      return( dict);
   }

   case JS_CARRAY:
   {
      NSMutableArray   *array;
      // create NSArray
      n = js_getlength( J, idx);

      inferior.J    = J;
      inferior.idx  = -1;
      inferior.type = "@";  // we want an object
      array         = [NSMutableArray arrayWithCapacity:n];

      for( i = 0; i < n; i++)
      {
         // push into our local varibale
         inferior.ap = mulle_metaabi_writer_make( &obj);
         js_getindex( J, idx, i);  // push on stack
         if( build_argument( &inferior))
            return( NO_OBJECT);
         js_pop( J, 1);

         [array addObject:obj];
      }
      return( array);
   }

   // https://github.com/ccxvii/mujs/blob/90aca80865e28a1b9be9bc5ef1118438f62e4f8f/jsvalue.c#L121
   // if its an object its always YES
   case JS_CBOOLEAN:
      obj = [NSNumber numberWithBool:YES];
      return( obj);

   case JS_CNUMBER:
      obj = [NSNumber numberWithDouble:js_tonumber( J, idx)];
      return( obj);

   case JS_CSTRING:
      obj = [NSString stringWithUTF8String:(char *) js_tostring( J, idx)];
      return( obj);


   default :
/*
   case JS_CFUNCTION:
   case JS_CSCRIPT:
   case JS_CEVAL:
   case JS_CCFUNCTION:
   case JS_CERROR:
   case JS_CREGEXP:
   case JS_CDATE:
   case JS_CMATH:
   case JS_CARGUMENTS:
   case JS_CITERATOR:
*/
      return( obj);  // can't deal with it

   case JS_CUSERDATA:
      obj = js_touserdata( J, idx, ID_TAG);
      return( obj);
   }
}


/*
 * For Objective-C methods known to be called with a single void * sized argument,
 * convert the Javascript argument to C/ObjC. If the method accepts an `int` for
 * example, an incoming JS double will be casted to an int.
 */
static int   get_voidptr_argument( char *type, js_State *J, int idx, void **param)
{
   double   d;

   switch( *type)
   {
   case _C_CLASS :
   case _C_ID    :
      *param = get_obj_argument( J, idx);
      if( *param == NO_OBJECT)
         return( -1);
      return( 0);

   case _C_PTR :
      if( ! js_isuserdata( J, idx, VOIDPTR_TAG))
         return( -1);
      *param = js_touserdata( J, idx, VOIDPTR_TAG);
      return( 0);

   case _C_CHARPTR :
      if( ! js_isstring( J, idx))
         return( -1);
      *param = (char *) js_tostring( J, idx);
      return( 0);

   case _C_BOOL :
      *param = (void *) (intptr_t) js_toboolean( J, idx);
      return( 0);

   case _C_CHR  :
   case _C_SHT  :
   case _C_INT  :
      *param = (void *) (intptr_t) js_tointeger( J, idx);
      return( 0);

   case _C_SEL  :
      *param = (void *) (intptr_t) js_toint32( J, idx);
      return( 0);

   case _C_UCHR :
   case _C_USHT :
   case _C_UINT  :
      d      = js_tonumber( J, idx);
      *param = (void *) (uintptr_t) jsV_numbertounsignedinteger( d);
      return( 0);

   case _C_LNG  :
      d      = js_tonumber( J, idx);
      *param = (void *) (uintptr_t) jsV_numbertolong( d);
      return( 0);

   case _C_ULNG  :
      d      = js_tonumber( J, idx);
      *param = (void *) (uintptr_t) jsV_numbertounsignedlong( d);
      return( 0);

   case _C_LNG_LNG  :
      d      = js_tonumber( J, idx);
      *param = (void *) (uintptr_t) jsV_numbertolonglong( d);
      return( 0);

   case _C_ULNG_LNG  :
      d      = js_tonumber( J, idx);
      *param = (void *) (uintptr_t) jsV_numbertounsignedlonglong( d);
      return( 0);

   /*
    * Tiny struct/union (fits in void*): build into a void*-sized buffer using
    * build_argument so struct member alignment is handled correctly, then
    * copy the resulting bytes into *param (void*-packing convention).
    */
   case _C_STRUCT_B :
   case _C_UNION_B  :
   {
      void              *tiny_buf;
      struct build_ctxt sub;

      tiny_buf  = 0;
      sub.ap    = mulle_metaabi_writer_make( &tiny_buf);
      sub.type  = type;
      sub.idx   = idx;
      sub.J     = J;
      if( build_argument( &sub))
         return( -1);
      *param = tiny_buf;
      return( 0);
   }

   default :
      return( -1);
   }
}


/*
 * Build an argument for an Objective-C method. The argument will be
 * passed in the MetaABI struct fashion. That means we have to deal
 * with all kinds of possible values here.
 */
static int   build_argument( struct build_ctxt *ctxt)
{
   BOOL                 flag;
   char                 *s;
   double               d;
   id                   obj;
   int                  i;
   int32_t              i32;
   long                 l;
   long long            ll;
   unsigned int         u;
   unsigned long        ul;
   unsigned long long   ull;
   void                 *p;
   int                  n;
   struct build_ctxt    inferior;

   switch( *ctxt->type)
   {
   case _C_ID :
      obj = get_obj_argument( ctxt->J, ctxt->idx);
      if( obj == NO_OBJECT)
         return( -1);

      mulle_metaabi_push_pointer( ctxt->ap, obj);
      return( 0);

   case _C_PTR :
      if( ! js_isuserdata( ctxt->J, ctxt->idx, VOIDPTR_TAG))
         return( -1);
      p = js_touserdata( ctxt->J, ctxt->idx, VOIDPTR_TAG);
      mulle_metaabi_push_pointer( ctxt->ap, p);
      return( 0);

   case _C_CHARPTR :
      if( ! js_isstring( ctxt->J, ctxt->idx))
         return( -1);
      s = (char *) js_tostring( ctxt->J, ctxt->idx);
      mulle_metaabi_push_pointer( ctxt->ap, s);
      return( 0);

   case _C_BOOL :
      // this gets promoted to int
      flag = js_toboolean( ctxt->J, ctxt->idx);
      mulle_metaabi_push_int( ctxt->ap, flag);
      return( 0);

   case _C_CHR  :
      i = js_tointeger( ctxt->J, ctxt->idx);
      mulle_metaabi_push_char( ctxt->ap, i);
      return( 0);

   case _C_SHT  :
      i = js_tointeger( ctxt->J, ctxt->idx);
      mulle_metaabi_push_short( ctxt->ap, i);
      return( 0);

   case _C_INT  :
      i = js_tointeger( ctxt->J, ctxt->idx);
      mulle_metaabi_push_int( ctxt->ap, i);
      return( 0);

   case _C_SEL  :
      i32 = js_toint32( ctxt->J, ctxt->idx);
      mulle_metaabi_push_int32( ctxt->ap, i32);
      return( 0);

   case _C_UCHR :
      d = js_tonumber( ctxt->J, ctxt->idx);
      u = jsV_numbertounsignedinteger( d);
      mulle_metaabi_push_unsignedchar( ctxt->ap, u);
      return( 0);

   case _C_USHT :
      d = js_tonumber( ctxt->J, ctxt->idx);
      u = jsV_numbertounsignedinteger( d);
      mulle_metaabi_push_unsignedshort( ctxt->ap, u);
      return( 0);

   case _C_UINT  :
      d = js_tonumber( ctxt->J, ctxt->idx);
      u = jsV_numbertounsignedinteger( d);
      mulle_metaabi_push_unsignedint( ctxt->ap, u);
      return( 0);

   case _C_LNG  :
      d = js_tonumber( ctxt->J, ctxt->idx);
      l = jsV_numbertolong( d);
      mulle_metaabi_push_long( ctxt->ap, l);
      return( 0);

   case _C_ULNG  :
      d  = js_tonumber( ctxt->J, ctxt->idx);
      ul = jsV_numbertounsignedlong( d);
      mulle_metaabi_push_long( ctxt->ap, ul);
      return( 0);

   case _C_FLT :
      d = js_tonumber( ctxt->J, ctxt->idx);
      mulle_metaabi_push_float( ctxt->ap, d);
      return( 0);

   case _C_DBL :
      d = js_tonumber( ctxt->J, ctxt->idx);
      mulle_metaabi_push_double( ctxt->ap, d);
      return( 0);

#ifdef _C_LNG_DBL
   case _C_LNG_DBL :
      d = js_tonumber( ctxt->J, ctxt->idx);
      mulle_metaabi_push_longdouble( ctxt->ap, d);
      return( 0);
#endif

   case _C_LNG_LNG  :
      d  = js_tonumber( ctxt->J, ctxt->idx);
      ll = jsV_numbertolonglong( d);
      mulle_metaabi_push_longlong( ctxt->ap, ll);
      return( 0);

   case _C_ULNG_LNG  :
      d   = js_tonumber( ctxt->J, ctxt->idx);
      ull = jsV_numbertounsignedlonglong( d);
      mulle_metaabi_push_unsignedlonglong( ctxt->ap, ull);
      return( 0);

   case _C_STRUCT_E :
      return( 0);

   case _C_ARY_B : // untested
      if( ! js_isarray( ctxt->J, ctxt->idx))
         return( -1);

      ctxt->type++;
      n            = js_getlength( ctxt->J, ctxt->idx);

      inferior     = *ctxt;
      inferior.idx = -1;
      for( i = 0; i < n; i++)
      {
         js_getindex( ctxt->J, ctxt->idx, i);  // push on stack
         if( build_argument( &inferior))
            return( -1);
         js_pop( ctxt->J, 1);
      }
      ctxt->ap  = inferior.ap;
      return( 0);

   // {?=ffii}16
   // if we have an array
   case _C_STRUCT_B :
      if( ! js_isarray( ctxt->J, ctxt->idx))
         return( -1);

      n = js_getlength( ctxt->J, ctxt->idx);
      s = strchr( ctxt->type, '=');
      if( s)
         ctxt->type = s;

      inferior     = *ctxt;
      inferior.idx = -1;

      for( i = 0; i < n; i++)
      {
         ++ctxt->type;

         inferior.type = ctxt->type;
         js_getindex( ctxt->J, ctxt->idx, i);  // push on stack
         if( build_argument( &inferior))
            return( -1);
         js_pop( ctxt->J, 1);

         ctxt->type = inferior.type;
      }
      ctxt->ap = inferior.ap;

      if( *++ctxt->type != _C_STRUCT_E)
         return( -1);
      return( 0);

   // (foo=i{?=i})  questionable
   case _C_UNION_B :
      ++ctxt->type;
      build_argument( ctxt);
      ++ctxt->idx;

      while( *ctxt->type)
      {
         if( *ctxt->type == _C_UNION_E)
            break;
         ++ctxt->type;
      }
      return( 0);

   default :
      return( -1);
   }
}


static void   js_Object_from_NSDictionary_toString(js_State *J)
{
    char  *key;

    // Initialize the buffer
    mulle_buffer_do(buffer)
    {
        // Start with opening brace
        mulle_buffer_add_string(buffer, "{");
        
        js_pushiterator(J, 0, 1);  // Push iterator for 'this' object
        while ((key = (char *) js_nextiterator(J, -1)))
        {
            if( mulle_buffer_get_length( buffer) > 1)
               mulle_buffer_add_char(buffer, ',');
            mulle_buffer_add_char(buffer, ' ');

            // Add property name
            mulle_buffer_add_string(buffer, key);
            mulle_buffer_add_string(buffer, ": ");
            
            // Get property value
            js_getproperty(J, 0, key);
            
            // Convert value to string based on its type
            if (js_isundefined(J, -1)) {
                mulle_buffer_add_string(buffer, "undefined");
            } else if (js_isnull(J, -1)) {
                mulle_buffer_add_string(buffer, "null");
            } else if (js_isobject(J, -1)) {
                // For objects, just show [object Object]
                mulle_buffer_add_string(buffer, "[object Object]");
            } else {
                // For other types, convert to string
                char *str = (char *) js_tostring(J, -1);
                mulle_buffer_add_string(buffer, str);
            }
            
            js_pop(J, 1);  // pop value
        }
        
        // Add closing brace
        mulle_buffer_add_string(buffer, "}");
        
        // Clean up stack
        js_pop(J, 1);  // pop iterator
        
        // Return the formatted string
        js_pushstring(J, mulle_buffer_get_string(buffer));
    }
}


/*
 * An Objective-C object is converted into a JS representation. A NSNumber
 * will be turned into a JS double. Non value objects are wrapped into a JS
 * userdata, which can then be used to as the receiver or as an argument
 * of further Objective-C method calls from JS:
 */
static void   push_object_js_value( js_State *J, id obj)
{
   int    i;
   id     key;
   id     value;
   char   *s;

   // we don't want to convert objects that have just passed through
   // alloc though. alloc/init are forbidden, retain/release/autorelease
   // are forbidden in JavaScript. This is to prevent leaks and the
   // problem that [NSString alloc] will be autoboxed to "" and then
   // init comes too late.

   assert( ! [obj mulleContainsProtocol:@protocol( MulleObjCClassCluster)]);

   switch( [obj jsObjectType])
   {
   default :
      js_pushnull( J);
      return;

   case isString :
      js_pushstring( J, [obj UTF8String]);
      return;

   case isBoolean :
      js_pushboolean( J, [obj boolValue]);
      return;

   case isNumber :
      js_pushnumber( J, [obj doubleValue]);
      return;

   case isArray :
      js_newarray( J);
      i = 0;
      for( value in obj)
      {
         push_object_js_value( J, value);
         js_setindex( J, -2, i);
         ++i;
      }
      return;

   case isDictionary :
      js_newobject( J);
      for( key in obj)
      {
         value = [obj objectForKey:key];
         push_object_js_value( J, value);
         s = [[key description] UTF8String];
         js_defproperty( J, -2, s, 0);
      }

      // Add the toString method
      js_newcfunction(J, js_Object_from_NSDictionary_toString, "toString", 0);
      js_defproperty(J, -2, "toString", JS_DONTENUM);
      return;

   case isObject :
      break;
   }

   js_getglobal( J, "Object");
   js_getproperty( J, -1, "prototype");
   js_newuserdata( J, ID_TAG, obj, 0);
   // now global is still below userdata
   // so clobber it with userdata and implicitly pop
   js_replace( J, -2);
}


/*
 * The general return value of a method is converted into a JS representation
 * for the MetaABI struct return.
 * If we have a struct, we push it into an array.
 */
static int   push_metaabi_return_value( char *type,
                                        struct mulle_metaabi_reader *ap,
                                        js_State *J)
{
   char                 *s;
   double               d;
   id                   obj;
   int                  i, n;
   long                 l;
   long long            ll;
   unsigned int         u;
   unsigned long        ul;
   unsigned long long   ull;
   void                 *p;

   switch( *type)
   {
   case _C_ID :
      obj = mulle_metaabi_next_pointer( *ap, id);
      push_object_js_value( J, obj);
      return( 0);

   case _C_PTR :
      p = mulle_metaabi_next_pointer( *ap, void *);
      js_getglobal( J, "Object");
      js_getproperty( J, -1, "prototype");
      js_newuserdata( J, VOIDPTR_TAG, p, 0);
      // now global is still below userdata
      // so clobber it with userdata and implicitly pop
      js_replace( J, -2);
      return( 0);

   case _C_CHARPTR :
      s = mulle_metaabi_next_pointer( *ap, char *);
      js_pushstring( J, s);
      return( 0);

#ifdef _C_BOOL
   case _C_BOOL  :
      i = mulle_metaabi_next_int( *ap);
      assert( i == YES || i == NO);
      js_newboolean( J, i);
      return( 0);
#endif

   case _C_CHR  :
      i = mulle_metaabi_next_char( *ap);
      js_pushnumber( J, (double) i);
      return( 0);

   case _C_SHT  :
      i = mulle_metaabi_next_short( *ap);
      js_pushnumber( J, (double) i);
      return( 0);

   case _C_INT  :
      i = mulle_metaabi_next_int( *ap);
      js_pushnumber( J, (double) i);
      return( 0);

   case _C_LNG  :
      l = mulle_metaabi_next_integer( *ap, long);
      js_pushnumber( J, (double) l);
      return( 0);

   case _C_LNG_LNG  :
      ll = mulle_metaabi_next_integer( *ap, long long);
      js_pushnumber( J, (double) ll);
      return( 0);

   case _C_UCHR  :
      u = mulle_metaabi_next_unsignedchar( *ap);
      js_pushnumber( J, (double) u);
      return( 0);

   case _C_USHT  :
      u = mulle_metaabi_next_unsignedshort( *ap);
      js_pushnumber( J, (double) u);
      return( 0);

   case _C_UINT  :
      u = mulle_metaabi_next_unsignedint( *ap);
      js_pushnumber( J, (double) u);
      return( 0);

   case _C_ULNG  :
      ul = mulle_metaabi_next_unsignedlong( *ap);
      js_pushnumber( J, (double) ul);
      return( 0);

   case _C_ULNG_LNG  :
      ull = mulle_metaabi_next_unsignedlonglong( *ap);
      js_pushnumber( J, (double) ull);
      return( 0);

   case _C_FLT  :
      d = mulle_metaabi_next_float( *ap);
      js_pushnumber( J, (double) d);
      return( 0);

   case _C_DBL  :
      d = mulle_metaabi_next_double( *ap);
      js_pushnumber( J, (double) d);
      return( 0);

#ifdef _C_LNG_DBL
   case _C_LNG_DBL  :
      d = mulle_metaabi_next_longdouble( *ap);
      js_pushnumber( J, (double) d);
      return( 0);
#endif

   case _C_ARY_B :
      s = type + 1;
      n = atoi( s);
      while( *s >= '0' && *s <= '9')
         ++s;

      js_newarray( J);
      for( i = 0; i < n; i++)
      {
         if( push_metaabi_return_value( s, ap, J))
         {
            js_pop( J, 2);  // pop undefined from push_meta call and array
//            js_pop( J, 1);  // get rid off array
            js_pushundefined( J);   // repush uindefined
            return( -1);
         }

         js_setindex( J, -2, i);  // push on stack
      }

      // s = _mulle_objc_signature_supply_typeinfo( s, NULL, NULL);
      return( 0);

   // we can just use the mulle_metaabi_functions to pull out the proper
   // values
   case _C_STRUCT_B :
      i = 0;
      s = strchr( type, '=');
      if( ! s)
         s = type;

      js_newarray( J);
      ++s;
      while( *s != _C_STRUCT_E)
      {
         if( push_metaabi_return_value( s, ap, J))
         {
            js_pop( J, 2);  // pop undefined from push_meta call and array
//            js_pop( J, 1);  // get rid off array
            js_pushundefined( J);   // repush uindefined
            return( -1);
         }

         js_setindex( J, -2, i);  // push on stack
         ++i;
         s = _mulle_objc_signature_supply_typeinfo( s, NULL, NULL);
      }
      return( 0);

   // we grab the first element and ignore the rest (what else ?)
   case _C_UNION_B :
      i = 0;
      s = strchr( type, '=');
      if( ! s)
         s = type;

      ++s;
      while( *s != _C_UNION_E)
      {
         if( push_metaabi_return_value( s, ap, J))
            return( -1);
         if( i != 0)
            js_pop( J, 1); // ignore everything but first
         ++i;
         s = _mulle_objc_signature_supply_typeinfo( s, NULL, NULL);
      }
      if( i == 0)
      {
         js_pushundefined( J);
         return( -1);
      }
      return( 0);

   default :
      js_pushundefined( J);
      return( -1);
   }
}


/*
 * The void pointer sized return value of a method is converted into
 * a JS representation.
 */
static void   push_voidptr_return_value( char *type, void *rval, js_State *J)
{
   switch( *type)
   {
   case _C_CLASS :
   case _C_ID    :
      push_object_js_value( J, rval);
      return;

   case _C_PTR :
      js_getglobal( J, "Object");
      js_getproperty( J, -1, "prototype");
      js_newuserdata( J, VOIDPTR_TAG, rval, 0);
      // now global is still below userdata
      // so clobber it with userdata and implicitly pop
      js_replace( J, -2);
      return;

   case _C_CHARPTR :
      js_pushstring( J, rval);
      return;

#ifdef _C_BOOL
   case _C_BOOL :
      js_pushboolean( J, (int) (rval != NULL));
      return;
#endif

   case _C_CHR      :
   case _C_SHT      :
   case _C_INT      :
   case _C_LNG      :
   case _C_LNG_LNG  :
      js_pushnumber( J, (double) (intptr_t) rval);
      return;

   case _C_UCHR      :
   case _C_USHT      :
   case _C_UINT      :
   case _C_ULNG      :
   case _C_ULNG_LNG  :
      js_pushnumber( J, (double) (uintptr_t) rval);
      return;

   default :
      js_pushundefined( J);
      return;
   }
}


/* There are two ways to call this function one is
   with objc_call( ...)
   and the other is with the -[object method] syntax.
   The javascript stack must already contain an Objective-C object as the
   receiver and a selector as a number, the (optional) other parameters then
   follow and will be packed according to the metaabi. The return value will
   be stuffed into a javascript object and value.
 */
void   mulle_js_objc_call( js_State *J)
{
   char                                    *signature;
   enum mulle_metaabi_param                paramKind;
   enum mulle_metaabi_param                rvalKind;
   id                                      obj;
   SEL                                     sel;
   size_t                                  size;
   struct _mulle_objc_class                *cls;
   struct _mulle_objc_descriptor           *descriptor;
   struct _mulle_objc_method               *method;
   struct _mulle_objc_universe             *universe;
   struct build_ctxt                       ctxt;
   struct mulle_metaabi_reader             reader;
   struct mulle_metaabi_writer             writer;
   struct mulle_objc_signatureenumerator   rover;
   struct mulle_objc_typeinfo              argInfo;
   struct mulle_objc_typeinfo              dummy;
   struct mulle_objc_typeinfo              rvalInfo;
   void                                    *param;
   void                                    *rval;

   //
   // it's not Objective-C where we can return nil, we return
   // undefined
   //
   obj = get_obj_argument( J, 1);
   if( obj == NO_OBJECT)
   {
      js_pushundefined( J);  // our nil
      return;
   }

   sel        = (SEL) js_toint32( J, 2);
   param      = NULL;
   cls        = _mulle_objc_object_get_isa( obj);

#ifdef USE_UNIVERSE
   universe   = _mulle_objc_class_get_universe( cls);
   descriptor = _mulle_objc_universe_lookup_descriptor( universe, sel);
   if( ! descriptor)
   {
      js_error( J, "method with selector %08x is unknown to %s (and the universe)\n",
                           sel, _mulle_objc_class_get_name( cls));
   }

   /*
    * If the descriptor is known to have multiple signatures, then
    * search through the class to find the actually used method
    * and extract its descriptor
    */
   if( ! _mulle_objc_universe_lookup_varyingtypedescriptor( universe, sel))
      goto found;
#endif
   method = mulle_objc_class_defaultsearch_method( cls, sel);
   if( ! method)
   {
      js_error( J, "method with selector %08x is unknown to class %s\n",
              sel, _mulle_objc_class_get_name( cls));
   }
   descriptor = _mulle_objc_method_get_descriptor( method);

found:
   signature  = _mulle_objc_descriptor_get_signature( descriptor);
   paramKind  = _mulle_objc_descriptor_get_metaabiparamtype( signature);

   if( paramKind == mulle_metaabi_param_struct)
   {
      size    = _mulle_objc_signature_sizeof_metabistruct( signature);
      param   = alloca( size);
      writer  = mulle_metaabi_writer_make( param);

      ctxt.J   = J;
      ctxt.idx = 3;
      ctxt.ap  = writer;

      /* do it again now */
      rover = mulle_objc_signature_enumerate( signature);
      {
         _mulle_objc_signatureenumerator_next( &rover, &dummy);
         _mulle_objc_signatureenumerator_next( &rover, &dummy);

         while( _mulle_objc_signatureenumerator_next( &rover, &argInfo))
         {
            ctxt.type = argInfo.type;
            if( build_argument( &ctxt))
            {
               js_error( J, "invalid argument #%d to method %s\n",
                                    ctxt.idx - 3, descriptor->name);
            }

            ctxt.idx++;
         }
         _mulle_objc_signatureenumerator_rval( &rover, &rvalInfo);
      }
      mulle_objc_signatureenumerator_done( &rover);
   }
   else
   {
      /*
       * Here we know that parameter is at most
       * void * sized and there is only one parameter max
       */
      rover = mulle_objc_signature_enumerate( signature);
      _mulle_objc_signatureenumerator_next( &rover, &dummy);
      _mulle_objc_signatureenumerator_next( &rover, &dummy);
      if( paramKind == mulle_metaabi_param_void_pointer)
      {
         _mulle_objc_signatureenumerator_next( &rover, &argInfo);
         if( get_voidptr_argument( argInfo.type, J, 3, &param))
         {
            js_error( J, "invalid argument to method %s\n", descriptor->name);
         }
      }
      _mulle_objc_signatureenumerator_rval( &rover, &rvalInfo);
      mulle_objc_signatureenumerator_done( &rover);
   }

#ifdef USE_UNIVERSE
   rval = MulleObjCObjectPerformSelector( obj, sel, (id) param);
#else
   rval = MulleObjCIMPCall( (IMP) _mulle_objc_method_get_implementation( method), obj, sel, (id) param);
#endif

   {
      rvalKind = mulle_objc_signature_get_metaabireturntype( signature);
      switch( rvalKind)
      {
      case mulle_metaabi_param_struct :
         reader = mulle_metaabi_reader_make( param);  // sic! not rval
         push_metaabi_return_value( rvalInfo.type, &reader, J);
         break;

      case mulle_metaabi_param_void_pointer :
         push_voidptr_return_value( rvalInfo.type, rval, J);
         break;

      default :
         break;
      }
   }
}


void   mulle_js_objc_getClass( js_State *J)
{
   char    *s;
   Class   cls;

   s   = (char *) js_tostring( J, 1);
   cls = MulleObjCLookupClassByNameUTF8String( s);

   js_getglobal( J, "Object");
   js_getproperty( J, -1, "prototype");
   js_newuserdata( J, ID_TAG, cls, 0);
   // now global is still below userdata
   // so clobber it with userdata and implicitly pop
   js_replace( J, -2);
}


static void   mulle_js_objc_register_selector( js_State *J)
{
   char   *s;
   SEL    sel;

   s   = (char *) js_tostring( J, 1);
   sel = MulleObjCCreateSelectorUTF8String( s);
   js_pushnumber( J, sel);
}


//
// Here we assemble the selector from key/value pairs
// first argument is a string ? then make it a class call
// ex:   objc( foo, "a:", 1, "b:", 2)
// ex:   objc( "Foo", "class")
//
// We recompose the stack so it looks like a regular call via
// objcCall
//
static int   rewrite_parameters( js_State *J)
{
   char                  *s;
   struct mulle_buffer   buffer;
   auto char             buf[ 256];
   int                   idx;
   SEL                   sel;
   int                   n;

   //
   // it's not Objective-C where we can return nil, we return
   // undefined
   //
   if( js_isstring( J, 1))
   {
      mulle_js_objc_getClass( J);  // assume this works
      js_replace( J, 1);
   }

   mulle_buffer_init_with_static_bytes( &buffer, buf, sizeof( buf), &mulle_default_allocator);
   {
      idx = 2;
      // now combine all the selectors into one
      do
      {
         s = (char *) js_tostring( J, idx);
         n = (int) strlen( s);
         if( idx > 2)
         {
            if( s[ n - 1] != ':')
               break;
            js_remove( J, idx); // keep first selector position, but remove fragments
         }
         else
            ++idx; // skip sel fragment
         ++idx; // skip arg

         mulle_buffer_add_bytes( &buffer, s, n);
      }
      while( js_isstring( J, idx));

      mulle_buffer_zero_last_byte( &buffer);
      s   = mulle_buffer_get_bytes( &buffer);
      sel = mulle_objc_methodid_from_string( s);
      js_pushnumber( J, (double) (uintptr_t) sel);

      js_replace( J, 2);
   }

   mulle_buffer_done( &buffer);

   return( idx);
}


void   mulle_js_objc_eval( js_State *J)
{
   rewrite_parameters( J);
   mulle_js_objc_call( J);
}


void   mulle_js_init_objc( js_State *J)
{
   js_newcfunction( J, mulle_js_objc_getClass, "objc_getClass", 1);
   js_setglobal( J, "objc_getClass");

   // passing "more" arguments than 2 is not a problem
   js_newcfunction( J, mulle_js_objc_call, "objc_call", 2);
   js_setglobal( J, "objc_call");

   js_newcfunction( J, mulle_js_objc_register_selector, "objc_registerSelector", 1);
   js_setglobal( J, "objc_registerSelector");

   // the general "noob" interface, slow but maps from objc [] quite nicely
   js_newcfunction( J, mulle_js_objc_eval, "objc", 2);
   js_setglobal( J, "objc");
}


@implementation MulleJS( MulleJSObjectiveC)


static void  *lookup_infraclass_by_name( void *universe, char *s)
{
   mulle_objc_classid_t            classid;
   struct _mulle_objc_infraclass   *cls;

   if( ! universe || ! s)
      return( Nil);

   assert( _mulle_objc_universe_is_initialized( universe));

   classid = mulle_objc_classid_from_string( s);
   cls     = _mulle_objc_universe_lookup_infraclass( universe, classid);
   return( cls);
}


static unsigned int  lookup_selector_by_name( void *universe, char *s)
{
   mulle_objc_methodid_t           methodid;
   struct _mulle_objc_descriptor   *desc;

   if( ! universe || ! s)
      return( 0);

   assert( _mulle_objc_universe_is_initialized( universe));

   methodid = mulle_objc_methodid_from_string( s);
   desc     = _mulle_objc_universe_lookup_descriptor( universe, methodid);
   return( desc ? desc->methodid : 0);
}


// our hook into MulleJS

- (void) includeJavaScript
{
   struct js_State      *J;
   struct jsObjectiveC   objc;

   J = _state;

   /*
    * Setup J to be able to parse and execute Objective-C code
    */
   objc.universe        = mulle_objc_object_get_universe( self);
   objc.call            = mulle_js_objc_call;
   objc.lookup_class    = lookup_infraclass_by_name;
   objc.lookup_selector = lookup_selector_by_name;

   js_enable_objective_c( J,  &objc);
   mulle_js_init_objc( J);
}

@end

