# MulleJS Library Documentation for AI
<!-- Keywords: javascript, interpreter, objective-c, bridge, quickjs, scripting -->

## 1. Introduction & Purpose

**MulleJS** embeds a JavaScript interpreter into Objective-C (mulle-objc). It
wraps the **MicroQuickJS** engine (`mquickjs`, provided by `mulle-quickjs`) in an
`NSObject` subclass called `MulleJS`, and installs a **bidirectional bridge**
between the two languages:

- Objective-C objects, classes, methods and structs are reachable from
  JavaScript, both as explicit calls (`objc_get_class()`, `objc_call()`,
  `objc()`) and as Objective-C **message-send syntax** (`[receiver sel:arg]`).
- JavaScript functions can become implementations of Objective-C methods, so a
  compiled Objective-C call site can end up running interpreted code
  (`objc_add_method()`).

It solves the problem of scripting a running mulle-objc program: a host can
create an interpreter, evaluate JavaScript that drives and overrides the
Objective-C runtime, and read the results back. The stated purpose is
**experimental**; the API surface is small and the internals are still being
ported from the earlier `mujs`-based version.

The library is a component of the `MulleWeb` family. It depends on
`MulleFoundationBase` (the MulleObjC runtime and Foundation) and on
`mulle-quickjs` (the engine). It does **not** depend on the `mujs` engine any
more; the old code paths are gone and the standard library is generated from
this project (see `mulle_js_stdlib.c` / `mulle_js_stdlib.sh`).

## 2. Key Concepts & Design Philosophy

1. **One interpreter per `MulleJS` instance.** `-[MulleJS init]` allocates a
   fixed-size heap (a 1 MiB buffer, `MULLE_JS_HEAP_SIZE`) and creates a
   `JSContext` over it with `JS_NewContext( heap, size, &mulle_js_stdlib)`. The
   engine has no `js_newstate()` of its own, so both the context and the heap it
   was built in are kept by the `MulleJS` object (`_state`, `_memory`).

2. **The engine is created from a caller-owned heap.** Because the standard
   library is a parameter to `JS_NewContext()`, the standard library itself is
   this project's (`mulle_js_stdlib-private.h`, generated from `mulle_js_stdlib.c`
   by `mulle_js_stdlib.sh`). It declares exactly two user classes
   (`MULLE_JS_ID_USERDATA_CLASS`, `MULLE_JS_VOIDPTR_USERDATA_CLASS`) used to wrap
   Objective-C objects and raw pointers. With the *stock* mqjs standard library
   (which declares none) wrapping is refused rather than reading out of bounds.

3. **Objective-C is opt-in syntax.** The message-send grammar is switched on by
   `JS_EnableObjectiveC( ctx, 1)`, separately from installing the hook, so an
   embedding that does not want sends does not get them. The bridge installs the
   send hook, a class lookup, and a type-name lookup (all three per context).

4. **Class lookup happens at the send, not at startup.** `[Foo bar]` writes the
   receiver as a bare name. The engine asks a hook
   (`JS_SetObjCClassLookupFunc`) once per send, so a class needs no global of its
   own, a class loaded after context creation is found, and a JavaScript variable
   of the same name wins (JavaScript keeps its own namespace).

5. **Type-name lookup is a grammar question.** `Foo *bar;` and `a * b;` are the
   same three tokens; the engine asks `JS_SetObjCTypeNameFunc` before reading a
   local declaration. The bridge answers with the C/Foundation words a method
   body is written with plus every class the runtime has (a class name *is* a
   type name). A declared name that is not a type (e.g. `NotAType x;`) stays a
   JavaScript syntax error. A declared type is parsed, not obeyed: a declared
   variable is an ordinary JavaScript variable.

6. **`nil`, `YES`, `NO`, `self`, and `@`-literals.** `nil` is JavaScript `null`
   and `null` is Objective-C `nil` in both directions; `YES`/`NO` are `true`/
   `false`; `self` is an alias for `this` inside an interpreted method; the `@`
   of `@[]`, `@{}`, `@()`, `@1` is dropped and the literal is the JavaScript one.

7. **Structs travel as arrays.** A C struct (`NSRange` included) is carried as a
   JavaScript array of its members, both as argument and return value (via the
   mulle-objc MetaABI). `NSRangeMake( 18, 30)` arrives as `[18, 30]`.

8. **Values convert both ways.** Objective-C value classes become JavaScript
   values (`NSString`→string, `NSNumber`→number, `NSNumber` bool→boolean,
   `NSNull`→null); `NSArray`/`NSDictionary` convert element by element; anything
   else becomes an `id` userdata. In the other direction a plain JavaScript
   object becomes an `NSMutableDictionary`, an array an `NSArray`, numbers/
   strings/booleans `NSNumber`/`NSString`, and null `nil` (or `NSNull` inside a
   collection, which cannot hold nil).

9. **The bridge owns object lifetimes.** The two wrapper classes have no engine
   finalizer: the engine must never release an Objective-C object. Conversely a
   JavaScript method installed on a class is kept alive for the runtime, but the
   *references into the interpreter* are dropped when the context goes away (see
   `mulle_js_uninit_objc()`); the method itself cannot be taken back.

10. **The engine's GC is compacting and there is no value stack.** These are
    matters for the C bridge internals (strings copied out before further engine
    calls, values rooted in `JSGCRef`), but they explain why a JS string returned
    by a low-level call is only valid until the next engine call.

## 3. Core API & Data Structures

All signatures below are copied verbatim from the public headers. Private
headers (`mulle-js-marshal-private.h`, `mulle-js-objc-call-private.h`,
`mulle_js_stdlib-private.h`, `mulle_js_stdlib_ids-private.h`) are **not** part of
the consumer API and are not documented here.

### 3.1. `MulleJS.h` — the interpreter object

The envelope header. Include it as `<MulleJS/MulleJS.h>`. It imports
`import.h` (which pulls in the dependencies) and defines the project version.

```objc
#define MULLE_JS_VERSION	((0 << 20) | (1 << 8) | 3)

#define MULLEJS_TAG   "MulleJS"
```

#### `@interface MulleJS : NSObject`

- **Purpose:** holds one JavaScript interpreter and its heap.
- **Key Fields (private ivars, for orientation only — do not access directly):**
  - `JSContext *_state` — the engine context.
  - `void *_memory` — the 1 MiB heap the context was built in.
  - `NSMutableDictionary *_objectTable` — the forwarding target (see below).

**Lifecycle:**

- `+ (BOOL) isStrict;` — class method; returns `YES`. `-[MulleJS init]` is the
  designated initializer (returns `nil` if the heap or the context cannot be
  made). Create instances with the mulle-objc factory `[MulleJS object]`.
- `- (void) finalize;` — implemented (not declared in the header). Calls
  `mulle_js_uninit_objc()`, frees the context and the heap, releases
  `_objectTable`.

**Script execution:**

- `- (BOOL) runScriptUTF8String:(char *) s;` — evaluates the NUL-terminated
  UTF-8 script `s` as a top-level program (`JS_Eval()`). Returns `YES` on
  success. On an uncaught exception it reports it with `-reportException:`
  (prints `MulleJS: <error>` and a stack trace to stdout via `mulle_printf`) and
  returns `NO`. A `NULL` argument returns `NO`. The script name is recorded as
  `<string>`.
- `- (BOOL) runScriptFileUTF8String:(char *) filename;` — reads the whole file
  and evaluates it; the filename is used as the script name in reports. Returns
  `NO` if the file cannot be opened or read, or on an uncaught exception.

**Extra class methods implemented in `MulleJS.m`** (not declared in the public
header, relevant to extenders):

- `+ (BOOL) includeBasicJavaScriptFunct;` — returns `YES`; when true, `init`
  registers a `write()` global (besides the `print()` the standard library
  already carries) and installs `stacktrace_js` (an `Error.prototype.toString`
  override that appends `stackTrace`).
- `- (void) registerGlobal:(JSCFunction *) func name:(char *) name length:(int) length;`
  — installs one host C function as a JavaScript global.

#### `@interface MulleJS( Forwarding) < NSMutableDictionary>`

Declares conformance to the `NSMutableDictionary` protocol. A message a
`MulleJS` instance does not implement is forwarded to `_objectTable` through the
mulle-objc catch-all `- (void *) forward:(void *) param` (which calls
`mulle_objc_object_call_variable_inline()` on `_objectTable`). Treat this as an
implementation detail; do not rely on a `MulleJS` as a dictionary.

#### Extension hook (not in a public header)

Categories can add JavaScript globals by implementing
`- (void) includeJavaScript`. `-[MulleJS init]` collects the `includeJavaScript`
implementations via `_MulleObjCClassSearchInstanceClobberChain()` and calls them
in `+load` order after the bridge is installed. The bridge itself is **not** in
this chain (it is installed first, directly, from `-init`, because a library
cannot depend on its own dependent).

### 3.2. `mulle-js-objective-c.h` — the Objective-C bridge (public C API)

Include it when you build a context of your own and want the bridge; the
`MulleJS` class already calls these for you.

```c
void   mulle_js_init_objc( JSContext *ctx);
void   mulle_js_uninit_objc( JSContext *ctx);
```

- `mulle_js_init_objc( ctx)` — switches the message-send syntax on
  (`JS_EnableObjectiveC`), installs the send hook (`JS_SetObjCSendFunc`), the
  class lookup (`JS_SetObjCClassLookupFunc`), the type-name lookup
  (`JS_SetObjCTypeNameFunc`), and registers the host globals and values (below).
  Call once per context, after it is created.
- `mulle_js_uninit_objc( ctx)` — the counterpart: drops the bridge's references
  into the interpreter. Call **before** the context is freed. Only JavaScript
  methods have anything to undo (the runtime cannot remove a method); after this
  a call to such a method reports that its function is gone rather than following
  a dangling pointer.

The functions behind the JavaScript globals are named in this header's comment
(`mulle_js_objc_get_class()`, `_call()`, `_register_selector()`, `_eval()`,
`_add_method()`), but those are static and not callable by a consumer.

### 3.3. JavaScript bridge globals (registered at runtime)

These are installed by `mulle_js_init_objc()` and are **not** declared in the
standard library; their spellings are JavaScript's (`objc_*` is the one place
the project prefix is not used). There is no C header for them — they are only
reachable from JavaScript.

- `objc_get_class( name )` — looks a class up by name and returns it wrapped as
  an `id` userdata. Throws a `TypeError` if the class is unknown.
- `objc_register_selector( name )` — creates/returns the selector's number as a
  32-bit integer, for use with `objc_call()`. Use this for the explicit
  interface; a selector that must not be added to the runtime is resolved
  internally instead.
- `objc_call( receiver, selectorNumber, ...args )` — dispatch through an
  already-registered selector number. `receiver` is anything that converts to an
  Objective-C object (a class being the usual one). Argument type conversions
  follow the method's runtime signature.
- `objc( receiver, "fragment:", arg, ... )` — the spelled-out interface with the
  selector written as fragments interleaved with arguments. A string receiver
  that names an existing class is the class; otherwise it is a value. Throws a
  `TypeError` instead of resolving an unknown class.
- `objc_add_method( className, selector, signature, function )` — installs the
  JavaScript `function` as an Objective-C method. A leading `+` on `selector`
  makes it a class method, no sign (or `-`) an instance method; the sign is
  dropped from the name. `signature` may be `null` when the method is already
  compiled (the runtime signature is then used, and a stated one is only checked
  against it and dropped); for a brand-new method the signature is required. A
  second registration for the same class/selector replaces the function (live
  reload). Returns `undefined`; throws on error.
- Value globals: `nil` (= `null`), `YES` (= `true`), `NO` (= `false`).
- Engine globals from the generated standard library: `print()`, `gc()`,
  `scriptArgs`; `write()` is added by `MulleJS`. `load()`, `setTimeout()`,
  `clearTimeout()`, `Date`, `performance` are stubbed to throw
  (`"<name>() is not available in MulleJS"`).
- `Object.prototype.__mulle_objc_send` is the method `[recv sel]` desugars to.

Inside a JavaScript method, `this` is the receiver wrapped as an `id` userdata;
`self` is an alias for `this`; the return value is converted back to the method's
declared return type through the MetaABI.

### 3.4. `MulleObjCDeps+MulleJS.h` — loader dependency declaration

Public because other libraries that depend on MulleJS declare their load in their
`MulleObjcLoader` class through it. Guarded by `#ifdef __MULLE_OBJC__`.

```objc
@interface MulleObjCDeps( MulleJS)

+ (struct _mulle_objc_dependency *) dependencies;

@end
```

`+dependencies` returns a static array generated from `objc-deps.inc` (built by
the mulle-objc developer tool set) and terminated by
`{ MULLE_OBJC_NO_CLASSID, MULLE_OBJC_NO_CATEGORYID }`.

### 3.5. `version.h` — version constants

```c
#define MUJS_OBJC_SIMP_VERSION  ((0 << 20) | (7 << 8) | 56)

static inline unsigned int   MulleJS_get_version_major( void);
static inline unsigned int   MulleJS_get_version_minor( void);
static inline unsigned int   MulleJS_get_version_patch( void);
```

`MulleJS_get_version_major()` / `_minor()` / `_patch()` decompose
`MUJS_OBJC_SIMP_VERSION` (major = `>> 20`, minor = `(>> 8) & 0xFFF`,
patch = `& 0xFF`). Note this is a different macro from `MULLE_JS_VERSION` in
`MulleJS.h`.

### 3.6. `import.h` / `generic/import.h`

Central include headers used by public headers (`import.h`) and by sources
(`import-private.h`). `import.h` imports the generated `_MulleJS-import.h`
(dependency headers: `<MulleFoundationBase/MulleFoundationBase.h>` and
`<mquickjs.h>`) and defines the symbol-visibility macro:

```c
#ifndef MULLE_JS_EXTERN_GLOBAL
# define MULLE_JS_EXTERN_GLOBAL MULLE_C_EXTERN_GLOBAL
#endif
```

Do not include `import.h` / `import-private.h` directly from application code;
include the umbrella headers instead.

## 4. Performance Characteristics

- **Interpreter creation:** `O(1)` but allocates a fixed 1 MiB heap
  (`MULLE_JS_HEAP_SIZE`) plus context/table overhead. It holds parsed bytecode as
  well as objects, so a script that builds large arrays allocates in that heap.
- **Script evaluation:** each `runScriptUTF8String:` parses and compiles the
  string (`JS_Eval()`) before running it — there is no compiled-script cache.
  `runScriptFileUTF8String:` additionally reads the whole file into a heap
  buffer. Evaluation is `O(size of script)` plus the script's own cost.
- **Objective-C dispatch (each send):** a class search plus a selector lookup by
  name (`mulle_objc_methodid_from_string()`, which does not register anything)
  per send; a bare-name receiver also costs a class lookup per send. No global is
  installed per class, so this scales with the universe rather than being
  precomputed. A resolved send to a compiled method costs what any other send
  costs.
- **Conversions:** `O(n)` and recursive for containers (an `NSArray`/`NSDictionary`
  converts element by element). Enumerating a JavaScript object for conversion to
  Objective-C goes through the VM's `Object.keys()` and sorts the keys, because
  mquickjs cannot enumerate an object from C (and keeps no property attributes).
  A dictionary's `toString()` is added as an enumerable property and is therefore
  reserved by name (`"toString"`), not filtered by an attribute.
- **Memory model:** the GC is mark-sweep and **compacting**, so it moves objects.
  Every JS string that outlives one engine call is copied out first
  (`JS_ToCString()`/`JS_ToCStringLen()` only guarantee a 5-byte scratch buffer).
  JavaScript values held across an allocating call must be rooted (`JSGCRef`).
- **Lifetimes:** an `id`/`void *` userdata has no finalizer, so an Objective-C
  object is never released by the engine; the bridge owns that lifetime.
- **Thread safety:** not thread-safe. The `MulleJS` object, its context and heap
  are single-threaded, and the bridge keeps process-global state (the method
  table, the `includeJavaScript` list in `MulleJS`). Do not evaluate scripts on
  one context from multiple threads, and do not create interpreters concurrently.
  Timers and a run loop do not exist (`setTimeout`/`clearTimeout` are stubs).

## 5. AI Usage Recommendations & Patterns

**Best practices**

1. Create an interpreter with the factory method `[MulleJS object]`, never with
   `-alloc`/`-new`. Do not release it manually; let its lifecycle run.
2. Check the `BOOL` from `runScriptUTF8String:` / `runScriptFileUTF8String:`.
   `NO` means an uncaught exception (already reported to stdout) or an I/O error.
3. For the explicit interface use `objc_get_class()` + `objc_register_selector()`
   + `objc_call()`; use the `[receiver sel:...]` sugar or `objc( receiver, ...)`
   when you want the selector written as text.
4. Prefer the sugar (`[NSString stringWithString:'x']`) in scripts: it resolves
   the class at the send, so it works for classes loaded later and does not
   pollute the global namespace.
5. Use `null`/`nil` and `YES`/`NO` rather than their numeric equivalents, so
   interpreted and compiled code agree (`if( x == nil)`, `[nil foo]`).
6. When implementing an Objective-C method in JavaScript via `objc_add_method()`,
   leave `signature` as `null` if the method is already compiled; supply it only
   for a method that exists nowhere else. Give the selector the `+`/`-` sign you
   would write in source.
7. If you build a context yourself, call `mulle_js_init_objc( ctx)` after creating
   it and `mulle_js_uninit_objc( ctx)` before freeing it.
8. Treat structs as JavaScript arrays of their members, and `NSDictionary` as a
   plain JavaScript object.

**Common pitfalls**

1. A `MulleJS` instance does not implement `NSMutableDictionary` for you; the
   `Forwarding` category only routes unimplemented messages to `_objectTable`.
2. `objc_add_method()` cannot take a method back — the runtime keeps it. After
   the interpreter is gone, calling such a method reports a missing JavaScript
   function and returns a zeroed value (nil/0/empty struct); it does not crash.
3. A JavaScript method may not outlive the interpreter that defined it. Register
   a new function (live reload) rather than expecting removal.
4. Do not assume mquickjs has `mujs`'s property attributes: a converted
   dictionary's `toString` is enumerable, so the bridge reserves the name.
5. The stock mqjs standard library declares no user classes, so `id`/`void *`
   userdata cannot be created against it. Use MulleJS's generated library.
6. A sent-to receiver that is not an object and is neither `null`/`undefined` is
   unresolved and yields `undefined`; `null`/`nil` yields `null`. A JavaScript
   `null` receiver is deliberately allowed (unlike a plain property read of
   `null`, which is a JavaScript `TypeError`).
7. `NSRange` and other structs are arrays, not location/length objects
   (`range[0]` is the location).
8. A non-null JavaScript object that cannot be converted as an `id` argument is
   refused rather than passed through (a partially converted argument would be
   worse). Inside a collection, `null` becomes `NSNull` because a collection
   cannot hold `nil`.

**Idiomatic usage**

```objc
MulleJS   *js;

js = [MulleJS object];                    // factory, not alloc/init
[js runScriptUTF8String:"print( 'hi');"]; // returns BOOL, reports own errors
```

```js
// Objective-C from JavaScript, three equivalent spellings:
[NSString stringWithString:'VfL Bochum 1848'];        // sugar
objc( 'NSString', 'stringWithString:', 'Bochum');     // spelled out
objc_call( objc_get_class( 'NSString'),               // explicit
           objc_register_selector( 'stringWithString:'),
           'Bochum');

// JavaScript as an Objective-C method:
objc_add_method( 'Adder', 'add:to:', 'i@:ii', function( a, b) { return( a + b); });
```

## 6. Integration Examples

### Example 1: Create an interpreter and run a script

```objc
#import <MulleJS/MulleJS.h>

#include <stdio.h>


int   main( int argc, char *argv[])
{
   MulleJS   *js;

   js = [MulleJS object];
   if( ! [js runScriptUTF8String:"print( 'VfL Bochum 1848');"])
   {
      mulle_printf( "the script failed\n");
      return( 1);
   }

   return( 0);
}
```

### Example 2: Call Objective-C from JavaScript (sugar and explicit interface)

```objc
#import <MulleJS/MulleJS.h>

#include <stdio.h>


typedef struct
{
   float   x;
   float   y;
} Point;


@interface Hello : NSObject

+ (void) printPoint:(Point) value;

@end


@implementation Hello

+ (void) printPoint:(Point) value
{
   mulle_printf( "%.f,%.f\n", value.x, value.y);
}

@end


int   main( int argc, char *argv[])
{
   MulleJS   *js;

   js = [MulleJS object];

   /*
    * A struct is a JavaScript array; both spellings of the send reach the
    * same dispatch. The sugar resolves the class by name at the send.
    */
   [js runScriptUTF8String:""
      "var cls = objc_get_class( 'Hello');\n"
      "var sel = objc_register_selector( 'printPoint:');\n"
      "objc_call( cls, sel, [ 18.0, 48.0]);\n"     /* explicit */
      "[Hello printPoint:[ 1.0, 8.0]];\n"           /* sugar    */
   ];

   return( 0);
}
```

### Example 3: Run a script file, then dispatch a class by name

```objc
#import <MulleJS/MulleJS.h>

#include <stdio.h>


@interface Dynamic : NSObject

+ (NSString *) report;

@end


@implementation Dynamic

+ (NSString *) report
{
   return( @"a class, resolved by name");
}

@end


int   main( int argc, char *argv[])
{
   MulleJS   *js;
   BOOL      success;

   js = [MulleJS object];

   /* Evaluate a whole file; the filename is used in error reports. */
   success = [js runScriptFileUTF8String:"setup.js"];
   if( ! success)
      return( 1);

   /* A class is resolved by name at the send, even one loaded at runtime. */
   success = [js runScriptUTF8String:"print( 'send: ' + [Dynamic report]);"];

   return( success ? 0 : 1);
}
```

### Example 4: Implement an Objective-C method in JavaScript

```objc
#import <MulleJS/MulleJS.h>

#include <stdio.h>


@interface Adder : NSObject

@end


/* Implemented in JavaScript at runtime; declared so the call site compiles. */
@interface Adder( JavaScript)

- (int) add:(int) a
         to:(int) b;

@end


@implementation Adder

@end


static char   script[] =
   "objc_add_method( 'Adder', 'add:to:', 'i@:ii', function( a, b)\n"
   "{\n"
   "   return( a + b);\n"
   "});\n";


int   main( int argc, char *argv[])
{
   Adder    *adder;
   MulleJS  *js;

   js = [MulleJS object];
   if( ! [js runScriptUTF8String:script])
      return( 1);

   adder = [Adder object];

   mulle_printf( "add:to: %d\n", [adder add:18 to:1830]);  /* -> JavaScript */

   return( 0);
}
```

## 7. Dependencies

Direct `mulle-sde` dependencies (from `.mulle/etc/sourcetree/config`):

- **MulleFoundationBase** — the MulleObjC runtime and Foundation classes used
  throughout (`NSObject`, `NSString`, `NSArray`, `NSDictionary`, `NSNumber`,
  `NSNull`, `MulleObjCDeps`, `MulleObjCLookupClassByNameUTF8String()`, selectors,
  the MetaABI). It provides `<MulleFoundationBase/MulleFoundationBase.h>`, which
  the generated import header includes. Marked `no-singlephase`.
- **mulle-quickjs** — the MicroQuickJS engine (`<mquickjs.h>`, linked as
  `libmulle-quickjs.a`): `JSContext`, `JSValue`, `JS_Eval()`, `JS_NewContext()`,
  the `JS_*` API and the standard-library helper functions. Fetched from the
  `objective-c` branch.
- **mulle-objc-tools** — a build-time tool dependency (`no-link`, `no-header`);
  it lists the mulle-objc runtime information contained in executables. Not
  linked into the library.

Transitive dependencies (used through the above, not declared directly):
`mulle-objc-runtime` (containers, universe, signatures, MetaABI),
`mulle-fprintf`, `mulle-c11`, `mulle-allocator`, `mulle-container`.
