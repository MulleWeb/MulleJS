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
void  test_twoparam_objc( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "objc( 'Hello', 'printInt:', 18, 'int:', 48); \n"
   ];
}


int  main( int argc, char *argv[])
{
   test_twoparam_objc();
   return( 0);
}
