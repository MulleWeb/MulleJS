//
// TEST: NSRange as a value, and a local declaration of one
//
// The one struct type a method body keeps writing, so it is the name that had
// to be added to the bridge's list of type names (test/64-typed-local covers
// the list itself). A struct is carried as a JavaScript array -- `{ 18, 30}`
// arrives as `[18, 30]` and goes back the same way, through MetaABI -- which is
// how the mujs bridge carried structs too, and there is nothing NSRange
// specific about it: test/10-parameter and test/20-returnvalue do this with a
// struct of their own.
//
// So what is checked here is the pair, because the two halves are what make a
// method body readable: a call that returns an NSRange arrives as the array,
// and `NSRange range = ...` is a declaration, not a syntax error. The value
// itself is looked at as the array it is -- `range[ 0]` is the location -- and
// not as a location/length object, which is a decision the bridge has not made
// (a struct is an array of its members, whatever it is called).
//
#import <MulleJS/MulleJS.h>

#include <stdio.h>


@interface RangeProbe : NSObject

+ (NSRange) probeRange;
+ (NSUInteger) sumOfRange:(NSRange) range;

@end


@implementation RangeProbe

+ (NSRange) probeRange
{
   return( NSRangeMake( 18, 30));
}


+ (NSUInteger) sumOfRange:(NSRange) range
{
   return( range.location + range.length);
}

@end


int   main( int argc, char *argv[])
{
   MulleJS   *js;
   BOOL      success;

   js = [MulleJS object];

   success = [js runScriptUTF8String:""
      "var cls = objc_get_class( 'RangeProbe');\n"
      "var sel = objc_register_selector( 'probeRange');\n"
      "var r   = objc_call( cls, sel);\n"
      "print( 'returned:  ' + r[ 0] + '/' + r[ 1]);\n"
      "\n"
      "/* the sugar: the receiver is a class, the argument is the array */\n"
      "print( 'argument:  ' + [RangeProbe sumOfRange:[ 18, 30]]);\n"
      "\n"
      "/* a declaration, which is what the type name is needed for */\n"
      "NSRange range = objc_call( cls, sel);\n"
      "print( 'declared:  ' + range[ 0] + '/' + range[ 1]);\n"
      "\n"
      "/* and a declared name that was never assigned is undefined, not a range */\n"
      "NSRange nothing;\n"
      "print( 'unassigned: ' + (nothing === undefined));\n"
   ];

   return( success ? 0 : 1);
}
