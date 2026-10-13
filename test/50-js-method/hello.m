//
// EXPERIMENT: Objective-C methods implemented in JavaScript
//
// Every mulle-objc IMP has the same MetaABI shape:
//
//    void   *(*)( void *self, mulle_objc_methodid_t _cmd, void *_param)
//
// So a single C function (the "trampoline") can serve as the IMP for every
// JavaScript method. JS calls `objc_addMethod( class, selector, types, fn)`,
// which stores `fn` in the mujs registry and adds a one-method methodlist
// with the trampoline as implementation to the class.
//
// A compiled call site like `[greeter sayHello:x]` then goes through the
// normal dispatch:
//
//    1st call:  inline cache miss -> icache->callback.call_cache_miss
//               -> refresh_method_nofail -> method search finds our method
//               -> trampoline IMP is put into the class cache -> called
//    Nth call:  cache hit -> trampoline
//
// The trampoline finds the JS function for (class, _cmd), converts the
// MetaABI _param into JS values according to the method signature, runs the
// interpreter and converts the JS return value back. No runtime patching
// needed. Compiled methods stay compiled, JS methods get interpreted.
//
// Experiment limitations: single MulleJS instance, instance methods only,
// small set of C types, JS functions must not outlive the MulleJS object.
//
#import <MulleJS/MulleJS.h>

#include <mujs.h>
#include <stdio.h>


#pragma mark - Objective-C side

@interface Greeter : NSObject

- (NSString *) name;   // compiled
- (void) greet;        // compiled, calls into JavaScript

@end


// declared here, but implemented in JavaScript at runtime
@interface Greeter( JavaScript)

- (void) sayHello:(NSString *) greeting;
- (NSString *) shout:(NSString *) s;
- (int) add:(int) a
         to:(int) b;
- (double) half:(double) d;

@end


@implementation Greeter

- (NSString *) name
{
   return( @"Objective-C");
}


- (void) greet
{
   mulle_printf( "-[Greeter greet] (compiled) calls -sayHello: (JavaScript)\n");
   [self sayHello:@"Hello World"];
}

@end


#pragma mark - trampoline

static struct
{
   js_State   *J;      // experiment: one interpreter only
} Self;


static void   registry_key( char *buf,
                            size_t len,
                            mulle_objc_classid_t classid,
                            mulle_objc_methodid_t methodid)
{
   snprintf( buf, len, "MulleJSMethod:%08lx:%08lx",
                       (unsigned long) classid,
                       (unsigned long) methodid);
}


static void   push_receiver( js_State *J, id obj)
{
   // same wrapping as mulle-js-objective-c.m, so the objc sugar works on it
   js_getglobal( J, "Object");
   js_getproperty( J, -1, "prototype");
   js_newuserdata( J, MULLE_JS_ID_USERDATA_TAG, obj, 0);
   js_replace( J, -2);
}


static void   push_id( js_State *J, id obj)
{
   if( ! obj)
   {
      js_pushnull( J);
      return;
   }
   if( [obj isKindOfClass:[NSString class]])
   {
      js_pushstring( J, [obj UTF8String]);
      return;
   }
   if( [obj isKindOfClass:[NSNumber class]])
   {
      js_pushnumber( J, [obj doubleValue]);
      return;
   }
   push_receiver( J, obj);
}


// _param is the value itself (MetaABI: single pointer sized argument)
static int   push_voidptr_value( js_State *J, char *type, void *value)
{
   switch( *type)
   {
   case _C_ID      :
   case _C_CLASS   :
      push_id( J, (id) value);
      return( 0);

   case _C_CHARPTR :
      if( value)
         js_pushstring( J, (char *) value);
      else
         js_pushnull( J);
      return( 0);

   case _C_BOOL    :
   case _C_CHR     :
   case _C_SHT     :
   case _C_INT     :
   case _C_LNG     :
   case _C_LNG_LNG :
      js_pushnumber( J, (double) (intptr_t) value);
      return( 0);

   case _C_UCHR     :
   case _C_USHT     :
   case _C_UINT     :
   case _C_ULNG     :
   case _C_ULNG_LNG :
   case _C_SEL      :
      js_pushnumber( J, (double) (uintptr_t) value);
      return( 0);
   }
   return( -1);
}


// _param points to a MetaABI struct, read the next value from it
static int   push_metaabi_value( js_State *J,
                                 char *type,
                                 struct mulle_metaabi_reader *ap)
{
   char   *s;

   switch( *type)
   {
   case _C_ID      :
   case _C_CLASS   :
      push_id( J, mulle_metaabi_next_pointer( *ap, id));
      return( 0);

   case _C_CHARPTR :
      s = mulle_metaabi_next_pointer( *ap, char *);
      if( s)
         js_pushstring( J, s);
      else
         js_pushnull( J);
      return( 0);

   case _C_BOOL    :
   case _C_CHR     :
      js_pushnumber( J, mulle_metaabi_next_char( *ap));
      return( 0);

   case _C_SHT     :
      js_pushnumber( J, mulle_metaabi_next_short( *ap));
      return( 0);

   case _C_INT     :
      js_pushnumber( J, mulle_metaabi_next_int( *ap));
      return( 0);

   case _C_UINT    :
      js_pushnumber( J, mulle_metaabi_next_unsignedint( *ap));
      return( 0);

   case _C_LNG     :
      js_pushnumber( J, mulle_metaabi_next_long( *ap));
      return( 0);

   case _C_ULNG    :
      js_pushnumber( J, mulle_metaabi_next_unsignedlong( *ap));
      return( 0);

   case _C_LNG_LNG :
      js_pushnumber( J, (double) mulle_metaabi_next_longlong( *ap));
      return( 0);

   case _C_FLT     :
      js_pushnumber( J, mulle_metaabi_next_float( *ap));
      return( 0);

   case _C_DBL     :
      js_pushnumber( J, mulle_metaabi_next_double( *ap));
      return( 0);
   }
   return( -1);
}


static id   object_from_js_value( js_State *J, int idx)
{
   if( js_isuserdata( J, idx, MULLE_JS_ID_USERDATA_TAG))
      return( (id) js_touserdata( J, idx, MULLE_JS_ID_USERDATA_TAG));
   if( js_isstring( J, idx))
      return( [NSString stringWithUTF8String:(char *) js_tostring( J, idx)]);
   if( js_isboolean( J, idx))
      return( [NSNumber numberWithBool:js_toboolean( J, idx)]);
   if( js_isnumber( J, idx))
      return( [NSNumber numberWithDouble:js_tonumber( J, idx)]);
   return( nil);
}


// JS return value on top of stack -> MetaABI return
static void   *return_js_value( js_State *J,
                                char *type,
                                enum mulle_metaabi_param rvalKind,
                                void *_param)
{
   struct mulle_metaabi_writer   writer;
   double                        d;

   switch( rvalKind)
   {
   case mulle_metaabi_param_void :
      return( NULL);

   case mulle_metaabi_param_void_pointer :
      switch( *type)
      {
      case _C_ID    :
      case _C_CLASS :
         return( object_from_js_value( J, -1));

      case _C_BOOL  :
         return( (void *) (intptr_t) js_toboolean( J, -1));
      }
      // integer like
      return( (void *) (intptr_t) js_tointeger( J, -1));

   case mulle_metaabi_param_struct :
      // return space is the _param block provided by the caller
      d      = js_tonumber( J, -1);
      writer = mulle_metaabi_writer_make( _param);
      switch( *type)
      {
      case _C_DBL :
         _mulle_metaabi_push( writer, double, d);
         return( _param);

      case _C_FLT :
         _mulle_metaabi_push( writer, float, (float) d);
         return( _param);

      case _C_LNG_LNG :
         _mulle_metaabi_push( writer, long long, (long long) d);
         return( _param);
      }
      break;

   default :
      break;
   }

   js_error( J, "unsupported return type \"%s\"", type);
   return( NULL);
}


static void   *mulle_js_method_trampoline( void *self,
                                           mulle_objc_methodid_t _cmd,
                                           void *_param)
{
   auto char                               key[ 64];
   char                                    *signature;
   enum mulle_metaabi_param                paramKind;
   enum mulle_metaabi_param                rvalKind;
   int                                     n;
   int                                     rc;
   js_State                                *J;
   struct _mulle_objc_class                *cls;
   struct _mulle_objc_class                *isa;
   struct _mulle_objc_method               *method;
   struct mulle_metaabi_reader             reader;
   struct mulle_objc_signatureenumerator   rover;
   struct mulle_objc_typeinfo              info;
   struct mulle_objc_typeinfo              rvalInfo;
   void                                    *rval;

   J   = Self.J;
   isa = _mulle_objc_object_get_isa( self);

   // the method we added, has the signature
   method    = mulle_objc_class_defaultsearch_method( isa, _cmd);
   signature = _mulle_objc_method_get_signature( method);

   // find the JS function, honoring inheritance
   for( cls = isa; cls; cls = _mulle_objc_class_get_superclass( cls))
   {
      registry_key( key, sizeof( key), _mulle_objc_class_get_classid( cls), _cmd);
      js_getregistry( J, key);
      if( js_iscallable( J, -1))
         break;
      js_pop( J, 1);
   }
   if( ! cls)
   {
      fprintf( stderr, "no JavaScript function for %s\n", _mulle_objc_method_get_name( method));
      abort();
   }

   push_receiver( J, self);   // this

   paramKind = mulle_objc_signature_get_metaabiparamtype( signature);
   rvalKind  = mulle_objc_signature_get_metaabireturntype( signature);
   reader    = mulle_metaabi_reader_make( _param);
   n         = 0;

   rover = mulle_objc_signature_enumerate( signature);
   {
      _mulle_objc_signatureenumerator_next( &rover, &info);  // self
      _mulle_objc_signatureenumerator_next( &rover, &info);  // _cmd
      while( _mulle_objc_signatureenumerator_next( &rover, &info))
      {
         if( paramKind == mulle_metaabi_param_struct)
            rc = push_metaabi_value( J, info.type, &reader);
         else
            rc = push_voidptr_value( J, info.type, _param);
         if( rc)
         {
            fprintf( stderr, "unsupported argument type \"%s\"\n", info.type);
            abort();
         }
         ++n;
      }
      _mulle_objc_signatureenumerator_rval( &rover, &rvalInfo);
   }
   mulle_objc_signatureenumerator_done( &rover);

   if( js_pcall( J, n))
   {
      fprintf( stderr, "JavaScript error in %s: %s\n",
                       _mulle_objc_method_get_name( method),
                       js_trystring( J, -1, "?"));
      js_pop( J, 1);
      return( NULL);
   }

   rval = return_js_value( J, rvalInfo.type, rvalKind, _param);
   js_pop( J, 1);
   return( rval);
}


#pragma mark - JavaScript side: objc_addMethod( class, selector, types, fn)

static void   js_objc_addMethod( js_State *J)
{
   auto char                       key[ 64];
   char                            *className;
   char                            *selName;
   char                            *signature;
   Class                           infra;
   mulle_objc_methodid_t           methodid;
   struct _mulle_objc_method       *method;
   struct _mulle_objc_methodlist   *list;
   struct _mulle_objc_universe     *universe;

   className = (char *) js_tostring( J, 1);
   selName   = (char *) js_tostring( J, 2);
   signature = (char *) js_tostring( J, 3);
   if( ! js_iscallable( J, 4))
      js_typeerror( J, "objc_addMethod: argument #4 must be a function");

   infra = MulleObjCLookupClassByNameUTF8String( className);
   if( ! infra)
      js_error( J, "objc_addMethod: unknown class \"%s\"", className);

   methodid = mulle_objc_methodid_from_string( selName);

   // remember the JS function
   registry_key( key, sizeof( key), _mulle_objc_infraclass_get_classid( infra), methodid);
   js_copy( J, 4);
   js_setregistry( J, key);

   // memory is "gifted" to the universe, freed when it goes down
   universe = _mulle_objc_infraclass_get_universe( infra);
   list     = _mulle_objc_universe_calloc( universe, 1, sizeof( struct _mulle_objc_methodlist));
   method   = &list->methods[ 0];

   list->n_methods              = 1;
   method->descriptor.methodid  = methodid;
   method->descriptor.name      = _mulle_objc_universe_strdup( universe, selName);
   method->descriptor.signature = _mulle_objc_universe_strdup( universe, signature);
   method->descriptor.bits      = 0;
   method->value                = mulle_js_method_trampoline;

   // also invalidates the caches, so a cached forward: would be gone
   if( mulle_objc_class_add_methodlist( _mulle_objc_infraclass_as_class( infra), list))
      js_error( J, "objc_addMethod: failed to add \"%s\" to \"%s\"", selName, className);

   js_pushundefined( J);
}


@implementation MulleJS( JavaScriptMethods)

// hook called by -[MulleJS init] for all categories
- (void) includeJavaScript
{
   Self.J = _state;

   js_newcfunction( _state, js_objc_addMethod, "objc_addMethod", 4);
   js_setglobal( _state, "objc_addMethod");
}

@end


#pragma mark - test

static char   script[] =
   "objc_addMethod( 'Greeter', 'sayHello:', 'v@:@', function( greeting)\n"
   "{\n"
   "   // MEMO: [this name] does not parse and [self name] with a local `self`\n"
   "   //       fails at runtime (\"unknown class\"), because the objc sugar\n"
   "   //       resolves the receiver by name with js_hasvar(), which can not\n"
   "   //       see locals of mujs \"lightweight\" functions. So use objc()\n"
   "   print( greeting + ' from JavaScript, says ' + objc( this, 'name') + '!');\n"
   "});\n"
   "\n"
   "objc_addMethod( 'Greeter', 'shout:', '@@:@', function( s)\n"
   "{\n"
   "   return( s.toUpperCase());\n"
   "});\n"
   "\n"
   "objc_addMethod( 'Greeter', 'add:to:', 'i@:ii', function( a, b)\n"
   "{\n"
   "   return( a + b);\n"
   "});\n"
   "\n"
   "objc_addMethod( 'Greeter', 'half:', 'd@:d', function( d)\n"
   "{\n"
   "   return( d / 2);\n"
   "});\n";


int   main( int argc, char *argv[])
{
   Greeter                       *greeter;
   MulleJS                       *js;
   mulle_objc_implementation_t   imp;
   struct _mulle_objc_universe   *universe;

   js = [MulleJS object];
   if( ! [js runScriptUTF8String:script])
   {
      mulle_printf( "script failed\n");
      return( 1);
   }

   greeter = [Greeter object];

   [greeter greet];                   // compiled -> JS -> compiled
   [greeter sayHello:@"Hello again"]; // compiled call site -> JS

   //
   // In a release build the trampoline is now in the class cache. With TAO
   // (debug, -fobjc-tao) threadaffine methods of threadaffine classes are
   // kept out of the cache, so every call goes through call_cache_miss to
   // get thread checked. That's build dependent, so not on stdout.
   //
   universe = _mulle_objc_object_get_universe( greeter);
   imp      = _mulle_objc_class_probe_implementation( _mulle_objc_object_get_isa( greeter),
                                                      @selector( sayHello:));
   fprintf( stderr, "trampoline cached: %s%s\n",
                    imp == (mulle_objc_implementation_t) mulle_js_method_trampoline ? "YES" : "NO",
                    (universe->debug.method_call & MULLE_OBJC_UNIVERSE_CALL_TAO_BIT)
                       ? " (TAO keeps threadaffine methods out of the cache)"
                       : "");

   mulle_printf( "shout: %s\n", [[greeter shout:@"vfl bochum"] UTF8String]);
   mulle_printf( "add:to: %d\n", [greeter add:18 to:1830]);
   mulle_printf( "half: %g\n", [greeter half:3697.0]);

   return( 0);
}
