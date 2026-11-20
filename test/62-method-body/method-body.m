//
// TEST: what an interpreted method body can say
//
// B1 of research/mjsbench/INTERPRETED-OBJC-PLAN.md: the declaration level, the
// words and literal forms an Objective-C method body is written with. None of it
// is about the runtime -- `self` and the @-literals are the engine's (see the
// @mulle-objc@ markers in mquickjs.c), `nil` and `YES`/`NO` are globals the
// bridge publishes -- and all of it is checked through *compiled* call sites,
// because that is the only place where the interpreted value and the compiled
// one can be seen to be the same thing.
//
//   self               an alias for `this`, the receiver of the method
//   nil                null, in both directions
//   YES / NO           true and false
//   @[] @{} @() @1     the @ is dropped and the literal is JavaScript's
//
// Two of these need an argument, and both are arguments about *narrowness*:
//
//   * `self` is an alias, so `var self = ...` does not compile while
//     Objective-C is enabled -- the same price `id` already pays. The last
//     method below is what it does not cost: a property named self is still a
//     property named self, because a keyword token is accepted where a property
//     name is expected (obj.self, { self: 1 }).
//   * nil is null and null is nil, which is what makes `if( x == nil)` in an
//     interpreted method mean what it means in a compiled one: the value a
//     method that returned nil gave back, compared against the constant.
//     Inside a collection null is still NSNull, because an NSArray cannot hold
//     nil -- and NSNull itself is reachable as objc( 'NSNull', 'null'), i.e. as
//     the object it is.
//
// Not here, and measured while writing this: a send to a *receiver* that is nil
// throws. `[nil foo]` desugars to `nil.__mulle_objc_send(...)` -- the send is a
// method on Object.prototype, which is what makes e.g. a wrapped object able to
// receive a message at all -- and reading a property of null is a TypeError in
// JavaScript. Compiled Objective-C sends to nil and does nothing; the send path
// needs a nullish guard to do the same, which is its own work item (see the
// plan). Nothing in this file depends on it.
//
#import <MulleJS/MulleJS.h>

#include <stdio.h>
#include <string.h>


@interface Greeter : NSObject

- (NSString *) title;   // compiled

@end


// Implemented in JavaScript at runtime (the script in main()), declared here so
// that the calls below are compiled calls to these selectors.
@interface Greeter( JavaScript)

- (NSString *) tag;                  // self as a receiver
- (id) giveSelf;                     // self as a value
- (id) nothing;                      // nil as a return value
- (BOOL) isNilValue:(id) other;      // nil in a comparison
- (BOOL) isHappy;                    // YES
- (BOOL) isSad;                      // NO
- (BOOL) isHappyIf:(BOOL) flag;      // YES/NO as an argument
- (int) literalCount;                // @[1, 2, 3].length
- (int) boxedSum;                    // @(42) + @1
- (id) emptyArray;                   // @[]
- (id) pair;                         // @{ @"a": @1, @"b": @2 }
- (int) propertyNamedSelf;           // ({ self: 7 }).self

@end


@implementation Greeter

- (NSString *) title
{
   return( @"Greeter");
}

@end


static char   script[] =
   "objc_add_method( 'Greeter', 'tag', '@@:', function()\n"
   "{\n"
   "   return( [self title] + '/interpreted');\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'giveSelf', '@@:', function()\n"
   "{\n"
   "   return( self);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'nothing', '@@:', function()\n"
   "{\n"
   "   return( nil);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'isNilValue:', 'B@:@', function( other)\n"
   "{\n"
   "   return( other == nil);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'isHappy', 'B@:', function()\n"
   "{\n"
   "   return( YES);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'isSad', 'B@:', function()\n"
   "{\n"
   "   return( NO);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'isHappyIf:', 'B@:B', function( flag)\n"
   "{\n"
   "   return( flag == YES);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'literalCount', 'i@:', function()\n"
   "{\n"
   "   return( @[1, 2, 3].length);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'boxedSum', 'i@:', function()\n"
   "{\n"
   "   return( @(42) + @1);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'emptyArray', '@@:', function()\n"
   "{\n"
   "   return( @[]);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'pair', '@@:', function()\n"
   "{\n"
   "   return( @{ @\"a\": @1, @\"b\": @2 });\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'propertyNamedSelf', 'i@:', function()\n"
   "{\n"
   "   return( ({ self: 7 }).self);\n"
   "});\n";


static int   failures;


static void   expect( int value, int expected, char *what)
{
   if( value != expected)
   {
      mulle_printf( "FAIL %s: expected %d, got %d\n", what, expected, value);
      ++failures;
      return;
   }
   mulle_printf( "ok   %s (%d)\n", what, value);
}


static void   expectString( NSString *s, char *expected, char *what)
{
   char   *c;

   c = s ? [s UTF8String] : NULL;
   if( ! c || strcmp( c, expected))
   {
      mulle_printf( "FAIL %s: expected \"%s\", got \"%s\"\n", what, expected,
                    c ? c : "(nil)");
      ++failures;
      return;
   }
   mulle_printf( "ok   %s (%s)\n", what, c);
}


int   main( int argc, char *argv[])
{
   NSArray        *empty;
   NSDictionary   *pair;
   MulleJS        *js;
   Greeter        *greeter;

   js = [MulleJS object];
   if( ! [js runScriptUTF8String:script])
   {
      mulle_printf( "FAIL the script did not run\n");
      return( 1);
   }

   greeter = [Greeter object];

   /* self is the receiver, and sending to it is a send like any other */
   expectString( [greeter tag], "Greeter/interpreted", "self as a receiver");

   /* and it is the receiver as a *value*: the same object, not a copy of it */
   expect( [greeter giveSelf] == greeter, 1, "self as a value");

   /* nil out, and nil back in: one notion of nil in both directions */
   expect( [greeter nothing] == nil, 1, "a JavaScript nil is Objective-C nil");
   expect( [greeter isNilValue:[greeter nothing]], 1, "nil == nil");
   expect( [greeter isNilValue:@"x"], 0, "a string is not nil");

   expect( [greeter isHappy], 1, "YES");
   expect( [greeter isSad], 0, "NO");
   expect( [greeter isHappyIf:YES], 1, "YES as an argument");
   expect( [greeter isHappyIf:NO], 0, "NO as an argument");

   /* the literals are the JavaScript ones, and the method signature boxes them */
   expect( [greeter literalCount], 3, "@[1, 2, 3].length");
   expect( [greeter boxedSum], 43, "@(42) + @1");
   empty = [greeter emptyArray];
   expect( [empty count] == 0, 1, "@[] is an empty NSArray");

   pair = [greeter pair];
   expect( [pair count] == 2, 1, "@{} has two entries");
   expect( [[pair objectForKey:@"a"] intValue] == 1, 1, "@{...} kept its values");

   /* the alias is one word, not a word in every position */
   expect( [greeter propertyNamedSelf], 7, "({ self: 7 }).self");

   return( failures ? 1 : 0);
}
