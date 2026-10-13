//
// TEST: Objective-C methods implemented in JavaScript
//
// The other direction of the bridge: a JavaScript function as the
// implementation of an Objective-C method. The methods are registered from the
// script below, while the calls are compiled Objective-C -- both paths through
// the bridge are exercised:
//
//    [greeter greet]                     compiled -> JavaScript -> compiled
//    [greeter sayHello:@"Hello again"]   compiled call site -> JavaScript
//
// The four registrations also cover the conversions the bridge distinguishes: a
// void * sized argument and return (sayHello:, shout:) and a MetaABI struct that
// does not fit into one (add:to: with two ints, half: with a double).
//
// Nothing here knows how any of that is done, and that is the point of the test:
// objc_add_method() is part of the library, so the test is a script, a category
// that declares the methods for the call sites, and the calls themselves.
//
#import <MulleJS/MulleJS.h>

#include <stdio.h>


@interface Greeter : NSObject

- (NSString *) name;   // compiled
- (void) greet;        // compiled, calls into JavaScript

@end


// Implemented in JavaScript at runtime. Declared here so that the call sites
// below are compiled calls to these selectors.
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


static char   script[] =
   "objc_add_method( 'Greeter', 'sayHello:', 'v@:@', function( greeting)\n"
   "{\n"
   "   print( greeting + ' from JavaScript, says ' + [this name] + '!');\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'shout:', '@@:@', function( s)\n"
   "{\n"
   "   return( s.toUpperCase());\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'add:to:', 'i@:ii', function( a, b)\n"
   "{\n"
   "   return( a + b);\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'half:', 'd@:d', function( d)\n"
   "{\n"
   "   return( d / 2);\n"
   "});\n";


int   main( int argc, char *argv[])
{
   Greeter   *greeter;
   MulleJS   *js;

   js = [MulleJS object];
   if( ! [js runScriptUTF8String:script])
   {
      mulle_printf( "script failed\n");
      return( 1);
   }

   greeter = [Greeter object];

   [greeter greet];                    // compiled -> JavaScript -> compiled
   [greeter sayHello:@"Hello again"];  // compiled call site -> JavaScript

   mulle_printf( "shout: %s\n", [[greeter shout:@"vfl bochum"] UTF8String]);
   mulle_printf( "add:to: %d\n", [greeter add:18 to:1830]);
   mulle_printf( "half: %g\n", [greeter half:3697.0]);

   return( 0);
}
