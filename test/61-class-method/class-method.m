//
// TEST: taking over a class method (+foo) -- and the same selector twice
//
// 60-replace shows that a compiled *instance* method can be replaced by
// JavaScript and reloaded. This is the other half, and it is the case that
// forces the bridge to name a method precisely:
//
//   1. a compiled +method is not reached through the infraclass, so a
//      registration that installs itself there is invisible to `[Adder ...]`
//      -- an interpreted class method has to go to the metaclass;
//   2. an infraclass and its metaclass report the *same* classid, so the
//      bridge's table, keyed by (universe, classid, methodid), cannot tell
//      +add:to: from -add:to:. Registering both would hand one of them the
//      other's function;
//   3. and the trampoline cannot tell them apart either if it looks for its
//      entry by walking `isa` and comparing classids.
//
// So the key carries the *kind* of class as well, which comes from the class
// the dispatch found the method on (`searchresult.class`) -- the one place that
// knows whether a metaclass answered. The two halves of the same selector are
// then registered with different bodies, and every send has to reach its own:
// that is the assertion which fails if the classid stands alone, and it is why
// this test exists rather than a test with two different selectors.
//
// The signatures are null here, which is the other half of the same idea: both
// methods are compiled, so the runtime knows the signature and this script would
// only be repeating what the compiler already decided -- and it could not repeat
// it faithfully, because the compiled form carries the ABI offsets and sizes of
// each argument ("i24@0:8i16i20") that nobody writes by hand. A stated signature
// is therefore compared with the digits dropped, refused when what is left
// differs, and never used: the compiled method keeps the signature its callers
// were compiled against. A method that is *not* compiled has no signature
// anywhere but in the script, so there `null` is refused.
//
#import <MulleJS/MulleJS.h>

#include <stdio.h>


@interface Adder : NSObject

+ (int) add:(int) a
         to:(int) b;        // compiled class method

- (int) add:(int) a
         to:(int) b;        // compiled instance method

@end


@implementation Adder

+ (int) add:(int) a
         to:(int) b
{
   return( a + b);
}


- (int) add:(int) a
         to:(int) b
{
   return( a + b);
}

@end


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


static int   run( MulleJS *js, char *script, char *what)
{
   if( [js runScriptUTF8String:script])
      return( 0);

   mulle_printf( "FAIL %s did not run\n", what);
   return( 1);
}


int   main( int argc, char *argv[])
{
   Adder    *adder;
   MulleJS  *js;

   js    = [MulleJS object];
   adder = [Adder object];

   expect( [Adder add:3 to:4], 7, "compiled +add:to:");
   expect( [adder add:3 to:4], 7, "compiled -add:to:");

   /*
    * Both halves of one selector, each with a body of its own. The class method
    * is named with the '+' the source would use, on the same class and the same
    * selector as the instance method.
    */
   if( run( js, ""
      "objc_add_method( 'Adder', 'add:to:', null, function( a, b)\n"
      "{\n"
      "   return( a + b + 1);\n"
      "});\n"
      "\n"
      "objc_add_method( 'Adder', '+add:to:', null, function( a, b)\n"
      "{\n"
      "   return( a * b);\n"
      "});\n", "the takeover script"))
   {
      return( 1);
   }

   expect( [Adder add:3 to:4], 12, "poked +add:to:");
   expect( [adder add:3 to:4], 8, "poked -add:to:");

   /*
    * A reload of one half, and the other half has to be where it was: the
    * metaclass entry is not a second copy of the infraclass entry.
    */
   if( run( js, ""
      "objc_add_method( 'Adder', '+add:to:', null, function( a, b)\n"
      "{\n"
      "   return( a - b);\n"
      "});\n", "the class method reload script"))
   {
      return( 1);
   }

   expect( [Adder add:3 to:4], -1, "reloaded +add:to:");
   expect( [adder add:3 to:4], 8, "reloaded -add:to: still");

   if( run( js, ""
      "objc_add_method( 'Adder', 'add:to:', null, function( a, b)\n"
      "{\n"
      "   return( b - a);\n"
      "});\n", "the instance method reload script"))
   {
      return( 1);
   }

   expect( [adder add:3 to:4], 1, "reloaded -add:to:");
   expect( [Adder add:3 to:4], -1, "reloaded +add:to: still");

   /*
    * What a signature is for. Stating one for a compiled method is allowed
    * while it agrees with the runtime, and noting the runtime already knows is
    * the point of `null`; stating a different one is a mistake about the method
    * being replaced and is refused. A method that is compiled nowhere has no
    * signature to fall back on, so `null` is refused there.
    */
   if( run( js, ""
      "var r;\n"
      "\n"
      "r = '';\n"
      "try { objc_add_method( 'Adder', '+add:to:', 'v@:', function( a, b) { return( 0); }); r += 'A'; }\n"
      "catch( e) { r += 'B'; }\n"
      "try { objc_add_method( 'Adder', '-neverCompiled:', null, function( a) { return( a); }); r += 'C'; }\n"
      "catch( e) { r += 'D'; }\n"
      "print( 'refused: ' + r);\n", "the refusal script"))
   {
      return( 1);
   }

   expect( [Adder add:3 to:4], -1, "a refusal registered nothing");

   /*
    * A stated signature is compared with the one the compiler wrote, which
    * carries the ABI offsets and sizes ("i24@0:8i16i20") that a hand-written
    * "i@:ii" does not -- so the comparison drops the digits, and this
    * registration is accepted on the strength of the type letters alone.
    */
   if( run( js, ""
      "var r;\n"
      "\n"
      "r = '';\n"
      "try { objc_add_method( 'Adder', '+add:to:', 'i@:ii', function( a, b) { return( a + b + 10); }); r += 'E'; }\n"
      "catch( e) { r += 'F'; }\n"
      "print( 'accepted: ' + r);\n", "the stated signature script"))
   {
      return( 1);
   }

   expect( [Adder add:3 to:4], 17, "a stated signature that agrees is accepted");
   expect( [adder add:3 to:4], 1, "the instance method is where it was");

   return( failures ? 1 : 0);
}
