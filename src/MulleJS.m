//
//  MulleJS.m
//  MulleJS
//
//  Copyright (c) 2020 Nat! - Mulle kybernetiK.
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
#define _GNU_SOURCE

#import "MulleJS.h"

#import "mulle-js-objective-c.h"

#import "import-private.h"

#include <stdio.h>
#include <string.h>
#include <stdlib.h>


//
// How much heap the interpreter gets.
//
// mquickjs takes its heap as a buffer from the caller -- there is no
// js_newstate() that sizes one itself -- so this has to be chosen here. It
// holds the parsed bytecode as well as the objects, which is why it is not
// merely "a few pages": a script that builds a big array at run time allocates
// in here.
//
#define MULLE_JS_HEAP_SIZE   (1024 * 1024)


//
// The message-send syntax needs js_objc_send() twice over: the generated
// standard library refers to it, so it has to be defined before the table that
// takes its address. It is a `static` function in this header, which is why it
// is included here rather than linked.
//
#include "mulle-objc-send.h"


//
// The host side of the generated standard library.
//
// The table in mulle_js_stdlib-private.h names these by symbol, because a
// standard library is generated from a *program* -- the engine keeps no copy of
// its own -- and the generator could not define what needs the engine. So the
// embedding program defines them, and this is that definition for the library.
//
// Everything else the table names (js_array_concat, js_string_slice, ...) comes
// from libmulle-quickjs.a.
//
// The names below are the generator's, not the project's: js_print, js_gc,
// js_load, js_setTimeout, js_clearTimeout and the Date/performance refusals are
// referenced from the table by those exact symbols, so they keep the engine's
// spelling -- renaming one here would break a regenerated table instead of
// failing to build. What MulleJS defines for itself, mulle_js_write and
// mulle_js_unsupported, carries the project prefix like the rest of the tree:
// neither is in the table, `write` being registered by name instead.
//
static void   mulle_js_print_values( JSContext *ctx, int argc, JSValue *argv,
                                     int newline)
{
   JSCStringBuf   buf;
   JSValue        s;
   const char     *c;
   size_t         len;
   int            i;

   for( i = 0; i < argc; i++)
   {
      if( i)
         putchar( ' ');

      //
      // JS_ToString(), not a C string dump: print() is the JavaScript one, so
      // an argument has to read the way it does in a string concatenation. It
      // also allocates, so `c` is not held across another call and argv stays
      // the engine's own storage -- argv[i] is re-read rather than copied.
      //
      s = JS_ToString( ctx, argv[ i]);
      if( JS_IsException( s))
         return;

      c = JS_ToCStringLen( ctx, &len, s, &buf);
      if( ! c)
         return;
      fwrite( c, 1, len, stdout);
   }

   if( newline)
      putchar( '\n');
}


// print( ...) -- one line, arguments separated by a space
static JSValue   js_print( JSContext *ctx, JSValue *this_val, int argc,
                           JSValue *argv)
{
   (void) this_val;

   mulle_js_print_values( ctx, argc, argv, 1);
   return( JS_UNDEFINED);
}


// write( ...) -- the same, without the line
static JSValue   mulle_js_write( JSContext *ctx, JSValue *this_val, int argc,
                           JSValue *argv)
{
   (void) this_val;

   mulle_js_print_values( ctx, argc, argv, 0);
   return( JS_UNDEFINED);
}


// gc() -- ask the compacting collector to run now
static JSValue   js_gc( JSContext *ctx, JSValue *this_val, int argc,
                        JSValue *argv)
{
   (void) this_val;
   (void) argc;
   (void) argv;

   JS_GC( ctx);
   return( JS_UNDEFINED);
}


//
// The rest of mqjs's globals have no meaning in an embedded interpreter, and
// pretending otherwise would be worse than refusing: `load` would have to bring
// a file into a heap the embedder sized, and the timers would have to own a
// run loop this library does not have. An interpreted method call is
// create -> run -> destroy, so there is nothing for a timer to fire into.
//
// They are still named, because the generated table references them whenever
// the example classes are not selected (see mqjs_stdlib.c).
//
static JSValue   mulle_js_unsupported( JSContext *ctx, const char *name)
{
   return( JS_ThrowTypeError( ctx, "%s() is not available in MulleJS", name));
}


static JSValue   js_load( JSContext *ctx, JSValue *this_val, int argc,
                          JSValue *argv)
{
   (void) this_val; (void) argc; (void) argv;
   return( mulle_js_unsupported( ctx, "load"));
}


static JSValue   js_setTimeout( JSContext *ctx, JSValue *this_val, int argc,
                                JSValue *argv)
{
   (void) this_val; (void) argc; (void) argv;
   return( mulle_js_unsupported( ctx, "setTimeout"));
}


static JSValue   js_clearTimeout( JSContext *ctx, JSValue *this_val, int argc,
                                  JSValue *argv)
{
   (void) this_val; (void) argc; (void) argv;
   return( mulle_js_unsupported( ctx, "clearTimeout"));
}


static JSValue   js_date_constructor( JSContext *ctx, JSValue *this_val,
                                      int argc, JSValue *argv)
{
   (void) this_val; (void) argc; (void) argv;
   return( mulle_js_unsupported( ctx, "Date"));
}


static JSValue   js_date_now( JSContext *ctx, JSValue *this_val, int argc,
                              JSValue *argv)
{
   (void) this_val; (void) argc; (void) argv;
   return( mulle_js_unsupported( ctx, "Date.now"));
}


static JSValue   js_performance_now( JSContext *ctx, JSValue *this_val,
                                     int argc, JSValue *argv)
{
   (void) this_val; (void) argc; (void) argv;
   return( mulle_js_unsupported( ctx, "performance.now"));
}


//
// The constructor the standard library installs on the `id` and `void *`
// classes. A wrapper is only ever created from C -- the engine has no idea what
// the host pointer means -- so building one from JavaScript is a mistake rather
// than something to support.
//
// Non-static because mulle_js_stdlib_ids-private.h declares it for the library;
// see that file for why the generator could not define it itself.
//
JSValue   mulle_js_userdata_constructor( JSContext *ctx, JSValue *this_val,
                                    int argc, JSValue *argv)
{
   (void) this_val;
   (void) argc;
   (void) argv;

   return( JS_ThrowTypeError( ctx,
                              "id() and void *() are not constructible"));
}


//
// Included last: the table below takes the address of every function above, and
// of js_objc_send() from the header.
//
#include "mulle_js_stdlib-private.h"


static const char *stacktrace_js =
   "Error.prototype.toString = function() {\n"
   "if (this.stackTrace) return this.name + ': ' + this.message + this.stackTrace;\n"
   "return this.name + ': ' + this.message;\n"
   "};\n";


#pragma mark - example begin

static struct
{
   struct mulle__pointerarray   includes;
} Self;


@implementation MulleJS

+ (void) initialize
{
   unsigned int             n;
   IMP                      *p;
   SEL                      sel;
   struct mulle_allocator   *allocator;

   // if this fails we need a mulle__functionpointerarray
   assert( sizeof( IMP) <= sizeof( void *));

   // keep _size alive, redo from start
   _mulle__pointerarray_reset( &Self.includes);

   sel       = @selector( includeJavaScript);
   n         = _MulleObjCClassSearchInstanceClobberChain( self, sel, NULL, 0);
   allocator = MulleObjCClassGetAllocator( self);
   p         = (IMP *) _mulle__pointerarray_advance( &Self.includes, n, allocator);
   _MulleObjCClassSearchInstanceClobberChain( self, sel, p, n);
}


+ (void) deinitialize
{
   _mulle__pointerarray_done( &Self.includes, MulleObjCClassGetAllocator( self));
   memset( &Self.includes, 0, sizeof( Self.includes));
}


static void   callIncludeJavaScriptMethods( MulleJS *self)
{
   unsigned int   n;
   IMP            *imps;

   /*
    * call includeJavaScript on call categories in order of +load
    * (i.e. MulleJS first, then the earliest loaded category etc.
    * This is inverse from regular method lookup, which starts add the last
    * loaded category
    *
    * The order is not incidental: mulle-objc requires a category that overrides
    * the method of another category to depend on it, so the chain is exactly
    * the dependency chain the categories declare, and a category that declares
    * none is in no particular order and an error at load time.
    */
   n    = _mulle__pointerarray_get_count( &Self.includes);
   imps = (IMP *) _mulle__pointerarray_get_pointers( &Self.includes);
   while( n)
      MulleObjCIMPCall0( imps[ --n], self, @selector( includeJavaScript));

}


+ (BOOL) isStrict
{
   return( YES);
}

+ (BOOL) includeBasicJavaScriptFunct
{
   return( YES);
}


//
// Report an uncaught script error. The old code let mujs's js_dostring() do
// this; the engine here hands the exception back instead, and swallowing it
// would leave a failing script looking like a script that did nothing.
//
// The backtrace is part of the report, not a debugging extra: for a parse error
// it *is* the position ("at <string>:12:34"), and a host that only gets "unexpected
// character in expression" has to guess where to put the cursor. The engine keeps
// both the position and the frames in the exception, so they are printed here --
// there is no second call that could fetch them later for the same exception.
//
- (void) reportException:(JSValue) exception
{
   JSCStringBuf   buf;
   JSGCRef        exception_ref;
   JSGCRef        stack_ref;
   JSValue        obj;
   const char     *s;

   obj = JS_GetException( _state);
   s   = JS_ToCString( _state, obj, &buf);
   if( s)
      mulle_printf( "MulleJS: %s\n", s);

   //
   // Both the exception and its backtrace are rooted: looking the property up
   // allocates, and the collector is compacting.
   //
   JS_AddGCRef( _state, &exception_ref);
   JS_AddGCRef( _state, &stack_ref);
   exception_ref.val = obj;
   stack_ref.val     = JS_UNDEFINED;

   stack_ref.val = JS_GetPropertyStr( _state, exception_ref.val, "stack");
   if( ! JS_IsException( stack_ref.val) &&
       ! JS_IsUndefined( stack_ref.val) &&
       ! JS_IsNull( stack_ref.val))
   {
      // printed right after it is fetched: JS_ToCString() points into the
      // engine's string, which only stays put until the next allocation
      s = JS_ToCString( _state, stack_ref.val, &buf);
      if( s)
         mulle_printf( "%s", s);
   }

   JS_DeleteGCRef( _state, &stack_ref);
   JS_DeleteGCRef( _state, &exception_ref);

   (void) exception;
}


//
// Register a global that the standard library does not carry. `print` is in the
// library (it is js_print), `write` is not.
//
- (void) registerGlobal:(JSCFunction *) func
                   name:(char *) name
                 length:(int) length
{
   JSValue   fn;

   fn = JS_NewCFunction( _state, func, name, length);
   if( ! JS_IsException( fn))
      JS_SetPropertyStr( _state, JS_GetGlobalObject( _state), name, fn);
}


- (instancetype) init
{
   Class   cls;

   _objectTable = [NSMutableDictionary new];

   cls     = [self class];
   _memory = malloc( MULLE_JS_HEAP_SIZE);
   if( ! _memory)
      return( nil);

   _state = JS_NewContext( _memory, MULLE_JS_HEAP_SIZE, &mulle_js_stdlib);
   if( ! _state)
   {
      free( _memory);
      _memory = NULL;
      return( nil);
   }

   // the interpreter can find the MulleJS object back, e.g. from a hook
   JS_SetContextOpaque( _state, self);

   if( [cls includeBasicJavaScriptFunct])
   {
      // print is already in the standard library; write is not
      [self registerGlobal:mulle_js_write
                      name:"write"
                    length:0];

      JS_Eval( _state, stacktrace_js, strlen( stacktrace_js), "MulleJS", 0);
   }

   //
   // The bridge goes first and is not part of the chain below: the categories
   // that follow add globals and functions and expect the Objective-C syntax
   // and its send hook to be there already. It cannot be a chain member either,
   // since its only predecessor -- MulleJS( Canvas) -- lives in a library that
   // depends on this one, and a library cannot depend on its own dependent.
   //
   mulle_js_init_objc( _state);

   callIncludeJavaScriptMethods( self);

   return( self);
}


- (BOOL) runScriptUTF8String:(char *) s
{
   JSGCRef   args_ref;
   JSValue   val;

   if( ! s)
      return( NO);

   //
   // scriptArgs exists for the same reason it does in mqjs: a script may look
   // at it. MulleJS does not feed it anything.
   //
   // Rooted while it is set: installing the property allocates, and the
   // collector is compacting, so a plain local would go stale at that point.
   //
   JS_AddGCRef( _state, &args_ref);
   args_ref.val = JS_NewArray( _state, 0);
   if( ! JS_IsException( args_ref.val))
      JS_SetPropertyStr( _state, JS_GetGlobalObject( _state), "scriptArgs",
                         args_ref.val);
   JS_DeleteGCRef( _state, &args_ref);

   val = JS_Eval( _state, s, strlen( s), "<string>", 0);
   if( JS_IsException( val))
   {
      [self reportException:val];
      return( NO);
   }
   return( YES);
}


- (BOOL) runScriptFileUTF8String:(char *) filename
{
   FILE      *f;
   char      *s;
   JSValue   val;
   long      n;
   BOOL      success;
   char      *buf;

   if( ! filename)
      return( NO);

   f = fopen( filename, "rb");
   if( ! f)
   {
      mulle_printf( "MulleJS: can not open %s\n", filename);
      return( NO);
   }

   if( fseek( f, 0, SEEK_END) < 0 || (n = ftell( f)) < 0 ||
       fseek( f, 0, SEEK_SET) < 0)
   {
      fclose( f);
      mulle_printf( "MulleJS: can not read %s\n", filename);
      return( NO);
   }

   buf = malloc( (size_t) n + 1);
   if( ! buf)
   {
      fclose( f);
      return( NO);
   }

   if( fread( buf, 1, (size_t) n, f) != (size_t) n)
   {
      free( buf);
      fclose( f);
      mulle_printf( "MulleJS: can not read %s\n", filename);
      return( NO);
   }
   fclose( f);
   buf[ n] = 0;

   // the engine copies what it needs while parsing, so the buffer can go
   s       = buf;
   val     = JS_Eval( _state, s, (size_t) n, filename, 0);
   success = ! JS_IsException( val);
   if( ! success)
      [self reportException:val];

   free( buf);
   return( success);
}


- (void) finalize
{
   // JavaScript methods a class was given point into this interpreter, so they
   // are dropped while it still exists. The methods stay on their classes.
   mulle_js_uninit_objc( _state);

   JS_FreeContext( _state);
   _state = NULL;

   free( _memory);
   _memory = NULL;

   [_objectTable release];
   _objectTable = nil;

   [super finalize];  // call at end
}


- (void *) forward:(void *) param
{
   assert( _objectTable); // window should not forward...
   return( mulle_objc_object_call_variable_inline( _objectTable,
                                                   (mulle_objc_methodid_t) _cmd,
                                                   param));
}

@end
