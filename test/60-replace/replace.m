//
// TEST: an interpreted method standing in for a compiled one
//
// The scenario this is about is "poking" a running runtime: a class that is
// already compiled gets one of its methods taken over by the interpreter, so
// that a compiled call site ends up in JavaScript and the source of that method
// can be edited while the program runs.
//
// Nothing new is needed for that -- objc_add_method() gives the class a
// methodlist, and the runtime searches methodlists newest first -- but until
// now only *new* methods were registered (see 50-js-method), which is the easy
// case: no compiled method exists that could win. Here the selector *is*
// compiled, and three things have to hold:
//
//   1. [adder add:3 to:4] from compiled code runs the JavaScript function
//      instead of the compiled implementation;
//   2. a compiled method that sends the selector itself is just another
//      call site, so it sees the replacement too -- that is what makes the
//      poke useful for a method that is called from its own class;
//   3. registering the same class and selector again swaps the body, which is
//      the live reload: the method is already installed, only the function
//      behind it changes;
//
// and a third selector that is never registered keeps running its compiled
// implementation, so taking over one method does not disturb the rest of the
// class.
//
// What all three rest on: the added methodlist is searched before the one the
// compiler produced (mulle_concurrent_pointerarray_reverseenumerate in
// mulle-objc-class-search.c), and adding it invalidates the caches of every
// class in the universe (mulle_objc_class_didadd_methodlist), so the sends
// above have to resolve again.
//
#import <MulleJS/MulleJS.h>

#include <stdio.h>


@interface Adder : NSObject

- (int) add:(int) a
         to:(int) b;        // compiled, then taken over by JavaScript

- (int) addTwice:(int) a
              to:(int) b;   // compiled, calls -add:to: above

- (int) multiply:(int) a
            with:(int) b;   // compiled, never registered, stays compiled

@end


@implementation Adder

- (int) add:(int) a
         to:(int) b
{
   return( a + b);
}


- (int) addTwice:(int) a
              to:(int) b
{
   return( [self add:a to:b] + [self add:a to:b]);
}


- (int) multiply:(int) a
            with:(int) b
{
   return( a * b);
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


int   main( int argc, char *argv[])
{
   Adder    *adder;
   MulleJS  *js;

   js    = [MulleJS object];
   adder = [Adder object];

   expect( [adder add:3 to:4], 7, "compiled -add:to:");
   expect( [adder addTwice:3 to:4], 14, "compiled -addTwice:to:");
   expect( [adder multiply:3 with:4], 12, "compiled -multiply:with:");

   /*
    * The poke. Same selector, same signature, a JavaScript function instead of
    * the compiled implementation.
    */
   if( ! [js runScriptUTF8String:""
      "objc_add_method( 'Adder', 'add:to:', 'i@:ii', function( a, b)\n"
      "{\n"
      "   return( a * b);\n"
      "});\n"])
   {
      mulle_printf( "FAIL the script did not run\n");
      return( 1);
   }

   expect( [adder add:3 to:4], 12, "poked -add:to:");
   expect( [adder addTwice:3 to:4], 24, "poked -addTwice:to:");
   expect( [adder multiply:3 with:4], 12, "compiled -multiply:with: still");

   /*
    * The reload: the method is already there, so this replaces the function the
    * trampoline calls. A live editing loop needs exactly this and nothing else.
    */
   if( ! [js runScriptUTF8String:""
      "objc_add_method( 'Adder', 'add:to:', 'i@:ii', function( a, b)\n"
      "{\n"
      "   return( a - b);\n"
      "});\n"])
   {
      mulle_printf( "FAIL the reload script did not run\n");
      return( 1);
   }

   expect( [adder add:3 to:4], -1, "reloaded -add:to:");
   expect( [adder addTwice:3 to:4], -2, "reloaded -addTwice:to:");

   return( failures ? 1 : 0);
}
