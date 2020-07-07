//
// Copyright (c) 2020 Nat!, Mulle kybernetiK
//
#define _GNU_SOURCE

#import "MulleJS.h"

#import "mulle-js-objective-c.h"

#import "import-private.h"

#include "mujs.h"
#include <string.h>
#include <stdlib.h>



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

static void jsB_repr(js_State *J)
{
	js_repr(J, 1);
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


@implementation MulleJS


+ (BOOL) isStrict
{
   return( YES);
}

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


- (instancetype) init
{
   MulleJS               *js;
   struct jsObjectiveC   objc;
   struct js_State       *J;

   _objectTable = [NSMutableDictionary new];

	_state = js_newstate( NULL, NULL, [[self class] isStrict] ? JS_STRICT : 0);
   J      = _state;

   objc.universe        = mulle_objc_object_get_universe( self);
   objc.call            = mulle_js_objc_call;
   objc.lookup_class    = lookup_infraclass_by_name;
   objc.lookup_selector = lookup_selector_by_name;

   js_enable_objective_c( J,  &objc);
  // js_setregistry( J, "MulleJS");

	js_newcfunction(J, jsB_gc, "gc", 0);
	js_setglobal(J, "gc");

	js_newcfunction(J, jsB_load, "load", 1);
	js_setglobal(J, "load");

	js_newcfunction(J, jsB_compile, "compile", 2);
	js_setglobal(J, "compile");

	js_newcfunction(J, jsB_print, "print", 0);
	js_setglobal(J, "print");

	js_newcfunction(J, jsB_write, "write", 0);
	js_setglobal(J, "write");

	js_newcfunction(J, jsB_read, "read", 0);
	js_setglobal(J, "read");

	js_newcfunction(J, jsB_repr, "repr", 0);
	js_setglobal(J, "repr");

	js_newcfunction(J, jsB_quit, "quit", 1);
	js_setglobal(J, "quit");

   mulle_js_init_objc( J);

	return( self);
}


- (BOOL) runScriptCString:(char *) s
{
   struct js_State       *J = _state;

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


- (BOOL) runScriptFileCString:(char *) filename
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
   return( mulle_objc_object_inlinecall_variablemethodid( _objectTable,
                                                          (mulle_objc_methodid_t) _cmd,
                                                          param));
}

@end
