#import <MulleJS/MulleJS.h>

#include <stdio.h>


@interface Hello : NSObject

+ (void) printInt:(int) a
              int:(int) b;

@end


@implementation Hello

+ (void) printInt:(int) a
              int:(int) b
{
   printf( "%s %d,%d\n", __FUNCTION__, a, b);
}


@end


/*
 * This doesn't work anymore because the NSNumber object
 * will be auto-converted to a `double` in JavaScript
 */


void  test_twoparam( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var cls=objc_get_class('Hello'); \n"
    "var sel=objc_register_selector('printInt:int:'); \n"
    "objc_call( cls, sel, 18, 48); \n"
   ];
}


int  main( int argc, char *argv[])
{
   test_twoparam();
   return( 0);
}
