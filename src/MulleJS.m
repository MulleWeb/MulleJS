//
// Copyright (c) 2020 Nat!, Mulle kybernetiK
//
#define _GNU_SOURCE

#import "MulleJS.h"

#import "import-private.h"

#import <MulleObjCValueFoundation/_MulleObjCConcreteNumber.h>

#include <mujs.h>
#include <string.h>
#include <stdlib.h>

// Using the universe should be better if classes with deep inheritance and multiple
// categories are called frequently. Hard to predict though.
#define USE_UNIVERSE

struct js_Value
{
   union {
      int boolean;
      double number;
      char shrstr[8];
      const char *litstr;
      void *memstr;
      void *object;
   } u;
   char pad[7]; /* extra storage for shrstr */
   char type; /* type tag and zero terminator for shrstr */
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



static void jsB_gc(js_State *_state)
{
	int report = js_toboolean(_state, 1);
	js_gc(_state, report);
	js_pushundefined(_state);
}

static void jsB_load(js_State *_state)
{
	int i, n = js_gettop(_state);
	for (i = 1; i < n; ++i) {
		js_loadfile(_state, js_tostring(_state, i));
		js_pushundefined(_state);
		js_call(_state, 0);
		js_pop(_state, 1);
	}
	js_pushundefined(_state);
}

static void jsB_compile(js_State *_state)
{
	const char *source = js_tostring(_state, 1);
	const char *filename = js_isdefined(_state, 2) ? js_tostring(_state, 2) : "[string]";
	js_loadstring(_state, filename, source);
}

static void jsB_print(js_State *_state)
{
	int i, top = js_gettop(_state);
	for (i = 1; i < top; ++i) {
		const char *s = js_tostring(_state, i);
		if (i > 1) putchar(' ');
		fputs(s, stdout);
	}
	putchar('\n');
	js_pushundefined(_state);
}

static void jsB_write(js_State *_state)
{
	int i, top = js_gettop(_state);
	for (i = 1; i < top; ++i) {
		const char *s = js_tostring(_state, i);
		if (i > 1) putchar(' ');
		fputs(s, stdout);
	}
	js_pushundefined(_state);
}


static void jsB_read(js_State *_state)
{
	const char *filename = js_tostring(_state, 1);
	FILE *f;
	char *s;
	int n, t;

	f = fopen(filename, "rb");
	if (!f) {
		js_error(_state, "cannot open file '%s': %s", filename, strerror(errno));
	}

	if (fseek(f, 0, SEEK_END) < 0) {
		fclose(f);
		js_error(_state, "cannot seek in file '%s': %s", filename, strerror(errno));
	}

	n = ftell(f);
	if (n < 0) {
		fclose(f);
		js_error(_state, "cannot tell in file '%s': %s", filename, strerror(errno));
	}

	if (fseek(f, 0, SEEK_SET) < 0) {
		fclose(f);
		js_error(_state, "cannot seek in file '%s': %s", filename, strerror(errno));
	}

	s = malloc(n + 1);
	if (!s) {
		fclose(f);
		js_error(_state, "out of memory");
	}

	t = fread(s, 1, n, f);
	if (t != n) {
		free(s);
		fclose(f);
		js_error(_state, "cannot read data from file '%s': %s", filename, strerror(errno));
	}
	s[n] = 0;

	js_pushstring(_state, s);
	free(s);
	fclose(f);
}

static void jsB_quit(js_State *_state)
{
	exit(js_tonumber(_state, 1));
}

static void jsB_repr(js_State *_state)
{
	js_repr(_state, 1);
}

static const char *require_js =
	"function require(name) {\n"
	"var cache = require.cache;\n"
	"if (name in cache) return cache[name];\n"
	"var exports = {};\n"
	"cache[name] = exports;\n"
	"Function('exports', read(name+'.js'))(exports);\n"
	"return exports;\n"
	"}\n"
	"require.cache = Object.create(null);\n"
;

static const char *stacktrace_js =
	"Error.prototype.toString = function() {\n"
	"if (this.stackTrace) return this.name + ': ' + this.message + this.stackTrace;\n"
	"return this.name + ': ' + this.message;\n"
	"};\n"
;


#pragma mark - example begin


#define ID_TAG        "id"
#define VOIDPTR_TAG   "void *"


@implementation MulleJS

static void   MulleJS_objc_getClass( js_State *J)
{
   char    *s;
   Class   cls;

   s   = (char *) js_tostring( J, 1);
   cls = MulleObjCLookupClassByName( s);

   js_getglobal( J, "Object");
   js_getproperty( J, -1, "prototype");
   js_newuserdata( J, ID_TAG, cls, 0);
}


static void   MulleJS_objc_registerSelector( js_State *J)
{
	char   *s;
   SEL    sel;

   s   = (char *) js_tostring( J, 1);
   sel = MulleObjCCreateSelector( s);
   js_pushnumber( J, sel);
}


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
static id   get_obj_argument( js_State *J, int idx)
{
   struct build_ctxt   inferior;
   id                  obj;
   char                *s;
   int                 i, n;
   
   obj = NO_OBJECT;
   switch( js_tovalue( J, idx)->type)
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
   switch(js_toobject(J, idx)->type)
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
      return( obj);  // can't deal withit

   case JS_CUSERDATA:
      obj = js_touserdata( J, idx, ID_TAG);
      return( obj);
   }
}


/*
 * For Objective-C methods known to be calles with a void * sized argument,
 * convert the Javascript argument. If the method accepts an `int` for
 * example, an incoming JS double will be casted to an int.
 */
static int   get_voidptr_argument( char *type, js_State *J, int idx, void **param)
{
   double   d;

   switch( *type)
   {
   case _C_ID :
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

   default :
      return( -1);
   }
}


/*
 * Build an argument for a Objective-C method. The argument will be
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

   case _C_LNG_DBL :
      d = js_tonumber( ctxt->J, ctxt->idx);
      mulle_metaabi_push_longdouble( ctxt->ap, d);
      return( 0);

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


/*
 * An Objective-C object is converted into a JS representation. A NSNumber
 * will be turned into a JS double. Non value objects are wrapped into a JS
 * userdata, which can then be used to as the receiver or as an argument
 * of further Objective-C method calls from JS:
 */
static void   push_object_js_value( js_State *J, id obj)
{
   int   i, n;
   id    key;
   id    value;

   switch( [obj jsObjectType])
   {
   case isNull :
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
         js_setindex( J, -1, i);
         ++i;
      }
      return;

   case isDictionary :
      js_newobject( J);
      for( key in obj)
      {
         value = [obj objectForKey:key];
         push_object_js_value( J, value);
         js_defproperty( J, -1, [[key description] UTF8String], JS_DONTENUM);
      }
      return;
      
   case isObject :
      js_getglobal( J, "Object");
      js_getproperty( J, -1, "prototype");
      js_newuserdata( J, ID_TAG, obj, 0);
      return;
   }
}


/*
 * The general return value of a method is converted into a JS representation
 * for the MetaABI struct return.
 * If we have a struct, we push it into an array.
 */
static int   extract_metaabi_return_value( char *type,
                                           struct mulle_metaabi_reader *ap,
                                           js_State *J)
{
   BOOL                 flag;
   char                 *s;
   double               d;
   id                   obj;
   int                  i, n;
   int32_t              i32;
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
      l = mulle_metaabi_next_integer( *ap, long long);
      js_pushnumber( J, (double) l);
      return( 0);

   case _C_UCHR  :
      i = mulle_metaabi_next_unsignedchar( *ap);
      js_pushnumber( J, (double) i);
      return( 0);

   case _C_USHT  :
      i = mulle_metaabi_next_unsignedshort( *ap);
      js_pushnumber( J, (double) i);
      return( 0);

   case _C_UINT  :
      i = mulle_metaabi_next_unsignedint( *ap);
      js_pushnumber( J, (double) i);
      return( 0);

   case _C_ULNG  :
      l = mulle_metaabi_next_unsignedlong( *ap);
      js_pushnumber( J, (double) l);
      return( 0);

   case _C_ULNG_LNG  :
      l = mulle_metaabi_next_unsignedlonglong( *ap);
      js_pushnumber( J, (double) l);
      return( 0);

   case _C_FLT  :
      d = mulle_metaabi_next_float( *ap);
      js_pushnumber( J, (double) d);
      return( 0);

   case _C_DBL  :
      d = mulle_metaabi_next_double( *ap);
      js_pushnumber( J, (double) d);
      return( 0);

   case _C_LNG_DBL  :
      d = mulle_metaabi_next_longdouble( *ap);
      js_pushnumber( J, (double) d);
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
         if( extract_metaabi_return_value( s, ap, J))
         {
            js_pop( J, 1);  // get rid off array
            js_pushundefined( J);
            return( -1);
         }

         js_setindex( J, -2, i);  // push on stack
         ++i;
         s = _mulle_objc_signature_supply_next_typeinfo( s, NULL);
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
static void   extract_voidptr_return_value( char *type, void *rval, js_State *J)
{
   switch( *type)
   {
   case _C_ID :
      push_object_js_value( J, rval);
      return;

   case _C_PTR :
      js_getglobal( J, "Object");
      js_getproperty( J, -1, "prototype");
      js_newuserdata( J, VOIDPTR_TAG, rval, 0);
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


static void   MulleJS_objc_call( js_State *J)
{
   char                                    *signature;
   enum mulle_metaabi_param                paramKind;
   enum mulle_metaabi_param                rvalKind;
   id                                      obj;
   int                                     idx;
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
   double                                  d;
   char                                    *s;
   
   //
   // it's not Objective-C where we can return nil, we return
   // undefined
   //
   obj = get_obj_argument( J, 1);
   if( obj == NO_OBJECT)
   {
      js_pushundefined( J);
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
      fprintf( stderr, "method with selector %08x is unknown to %s (and the universe)\n",
                           sel, _mulle_objc_class_get_name( cls));
      abort();
   }
   
   /*
    * If the descriptor is known to have multiple signatures, then
    * search through the class to find the actually used method
    * and extract its descriptor
    */
   if( ! _mulle_objc_universe_lookup_varyingsignaturedescriptor( universe, sel))
      goto found;
#endif
   method = mulle_objc_class_defaultsearch_method( cls, sel);
   if( ! method)
   {
      fprintf( stderr, "method with selector %08x is unknown to class %s\n",
              sel, _mulle_objc_class_get_name( cls));
      abort();
   }
   descriptor = _mulle_objc_method_get_descriptor( method);

found:
   signature  = _mulle_objc_descriptor_get_signature( descriptor);
   paramKind  = mulle_objc_signature_get_metaabiparamtype( signature);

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
               fprintf( stderr, "invalid argument #%d to method %s\n",
                                    ctxt.idx - 3, descriptor->name);
               js_pushundefined( J);
               return;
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
            fprintf( stderr, "invalid argument to method %s\n", descriptor->name);
            js_pushundefined( J);
            return;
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
   
   rvalKind = mulle_objc_signature_get_metaabireturntype( signature);
   switch( rvalKind)
   {
   case mulle_metaabi_param_struct :
      reader = mulle_metaabi_reader_make( param);  // sic! not rval
      extract_metaabi_return_value( rvalInfo.type, &reader, J);
      break;

   case mulle_metaabi_param_void_pointer :
      extract_voidptr_return_value( rvalInfo.type, rval, J);
      break;

   default :
      js_pushundefined( J);
   }
}



#pragma mark - example end

+ (BOOL) isStrict
{
   return( YES);
}


- (instancetype) init
{
   MulleJS   *js;

   _objectTable = [NSMutableDictionary new];

	_state = js_newstate( NULL, NULL, [[self class] isStrict] ? JS_STRICT : 0);

  // js_setregistry( _state, "MulleJS");

	js_newcfunction(_state, jsB_gc, "gc", 0);
	js_setglobal(_state, "gc");

	js_newcfunction(_state, jsB_load, "load", 1);
	js_setglobal(_state, "load");

	js_newcfunction(_state, jsB_compile, "compile", 2);
	js_setglobal(_state, "compile");

	js_newcfunction(_state, jsB_print, "print", 0);
	js_setglobal(_state, "print");

	js_newcfunction(_state, jsB_write, "write", 0);
	js_setglobal(_state, "write");

	js_newcfunction(_state, jsB_read, "read", 0);
	js_setglobal(_state, "read");

	js_newcfunction(_state, jsB_repr, "repr", 0);
	js_setglobal(_state, "repr");

	js_newcfunction(_state, jsB_quit, "quit", 1);
	js_setglobal(_state, "quit");

   js_newcfunction(_state, MulleJS_objc_getClass, "objc_getClass", 1);
   js_setglobal(_state, "objc_getClass");

   // passing "more" arguments than 3 is not a problem
   js_newcfunction(_state, MulleJS_objc_call, "objc_call", 3);
   js_setglobal(_state, "objc_call");

	js_newcfunction(_state, MulleJS_objc_registerSelector, "objc_registerSelector", 1);
	js_setglobal(_state, "objc_registerSelector");

	js_dostring(_state, require_js);
	js_dostring(_state, stacktrace_js);

	return( self);
}


- (BOOL) runScriptCString:(char *) s
{
	js_newarray(_state);
//	i = 0;
//	while (xoptind < argc) {
//		js_pushstring(_state, argv[xoptind++]);
//		js_setindex(_state, -2, i++);
//	}
	js_setglobal(_state, "scriptArgs");

	if( js_dostring(_state, s))
		return( NO);
	return( YES);
}


- (BOOL) runScriptFileCString:(char *) filename
{
	js_newarray(_state);
//	i = 0;
//	while (xoptind < argc) {
//		js_pushstring(_state, argv[xoptind++]);
//		js_setindex(_state, -2, i++);
//	}
	js_setglobal(_state, "scriptArgs");

	if( js_dofile(_state, filename))
		return( NO);
	return( YES);
}


- (void) finalize
{
	js_gc(_state, 0);
	js_freestate(_state);
   _state = 0;

   [_objectTable release];
   _objectTable = nil;

   [super finalize];  // call at end
}


- (void *) forward:(void *) param
{
   assert( _objectTable); // window should not forward...
   return( mulle_objc_object_inlinecall_variablemethodid( _objectTable,
                                                          (mulle_objc_methodid_t) _cmd,
                                                          param));
}

@end
