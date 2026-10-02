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

#include "mujs.h"
#include <string.h>
#include <stdlib.h>


#if 0
static void jsB_gc(js_State *J)
{
	int report = js_toboolean(J, 1);
	js_gc(J, report);
	js_pushundefined(J);
}

static void jsB_load(js_State *J)
{
	int i, n = js_gettop(J);
	for (i = 1; i < n; ++i) {
		js_loadfile(J, js_tostring(J, i));
		js_pushundefined(J);
		js_call(J, 0);
		js_pop(J, 1);
	}
	js_pushundefined(J);
}

static void jsB_compile(js_State *J)
{
	const char *source = js_tostring(J, 1);
	const char *filename = js_isdefined(J, 2) ? js_tostring(J, 2) : "[string]";
	js_loadstring(J, filename, source);
}
#endif

static void jsB_print(js_State *J)
{
	int i, top = js_gettop(J);
	for (i = 1; i < top; ++i) {
		const char *s = js_tostring(J, i);
		if (i > 1) putchar(' ');
		fputs(s, stdout);
	}
	putchar('\n');
	js_pushundefined(J);
}

static void jsB_write(js_State *J)
{
	int i, top = js_gettop(J);
	for (i = 1; i < top; ++i) {
		const char *s = js_tostring(J, i);
		if (i > 1) putchar(' ');
		fputs(s, stdout);
	}
	js_pushundefined(J);
}

#if 0
static void jsB_read(js_State *J)
{
	const char *filename = js_tostring(J, 1);
	FILE *f;
	char *s;
	int n, t;

	f = fopen(filename, "rb");
	if (!f) {
		js_error(J, "cannot open file '%s': %s", filename, strerror(errno));
	}

	if (fseek(f, 0, SEEK_END) < 0) {
		fclose(f);
		js_error(J, "cannot seek in file '%s': %s", filename, strerror(errno));
	}

	n = ftell(f);
	if (n < 0) {
		fclose(f);
		js_error(J, "cannot tell in file '%s': %s", filename, strerror(errno));
	}

	if (fseek(f, 0, SEEK_SET) < 0) {
		fclose(f);
		js_error(J, "cannot seek in file '%s': %s", filename, strerror(errno));
	}

	s = malloc(n + 1);
	if (!s) {
		fclose(f);
		js_error(J, "out of memory");
	}

	t = fread(s, 1, n, f);
	if (t != n) {
		free(s);
		fclose(f);
		js_error(J, "cannot read data from file '%s': %s", filename, strerror(errno));
	}
	s[n] = 0;

	js_pushstring(J, s);
	free(s);
	fclose(f);
}

static void jsB_quit(js_State *J)
{
	exit(js_tonumber(J, 1));
}
#endif

static void jsB_repr(js_State *J)
{
	js_repr(J, 1);
}

#if 0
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
#endif

static const char *stacktrace_js =
	"Error.prototype.toString = function() {\n"
	"if (this.stackTrace) return this.name + ': ' + this.message + this.stackTrace;\n"
	"return this.name + ': ' + this.message;\n"
	"};\n"
;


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


- (instancetype) init
{
   struct js_State   *J;
   Class             cls;

   _objectTable = [NSMutableDictionary new];

   cls    = [self class];
	_state = js_newstate( NULL, NULL, [cls isStrict] ? JS_STRICT : 0);
   J      = _state;

   js_getglobal(J, "Object");
   js_getproperty(J, -1, "prototype");
   js_newuserdata( J, MULLEJS_TAG, self, 0);
   js_setregistry(J, "MulleJS");

  // js_setregistry( J, "MulleJS");
   if( [cls includeBasicJavaScriptFunct])
   {
#if 0
   js_newcfunction(J, jsB_gc, "gc", 0);
   js_setglobal(J, "gc");

   js_newcfunction(J, jsB_load, "load", 1);
   js_setglobal(J, "load");

   js_newcfunction(J, jsB_compile, "compile", 2);
   js_setglobal(J, "compile");
#endif
      js_newcfunction(J, jsB_print, "print", 0);
      js_setglobal(J, "print");

      js_newcfunction(J, jsB_write, "write", 0);
      js_setglobal(J, "write");

#if 0
      js_newcfunction(J, jsB_read, "read", 0);
      js_setglobal(J, "read");
#endif
      js_newcfunction(J, jsB_repr, "repr", 0);
      js_setglobal(J, "repr");
#if 0
      js_newcfunction(J, jsB_quit, "quit", 1);
      js_setglobal(J, "quit");
#endif

      // js_dostring(J, require_js);
      js_dostring(J, stacktrace_js);
   }

   callIncludeJavaScriptMethods( self);

	return( self);
}


- (BOOL) runScriptUTF8String:(char *) s
{
   struct js_State   *J = _state;

	js_newarray(J);
//	i = 0;
//	while (xoptind < argc) {
//		js_pushstring(J, argv[xoptind++]);
//		js_setindex(J, -2, i++);
//	}
	js_setglobal(J, "scriptArgs");

	if( js_dostring(J, s))
		return( NO);
	return( YES);
}


- (BOOL) runScriptFileUTF8String:(char *) filename
{
   struct js_State   *J = _state;

	js_newarray(J);
//	i = 0;
//	while (xoptind < argc) {
//		js_pushstring(J, argv[xoptind++]);
//		js_setindex(J, -2, i++);
//	}
	js_setglobal(J, "scriptArgs");

	if( js_dofile(J, filename))
		return( NO);
	return( YES);
}


- (void) finalize
{
   struct js_State   *J = _state;

	js_gc(J, 0);
	js_freestate(J);
   _state = 0;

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
