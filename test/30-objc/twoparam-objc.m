#import <MulleJS/MulleJS.h>

#include <stdio.h>

struct IntInt
{
   int  a;
   int  b;
};


@interface Hello : NSObject

+ (struct IntInt) intInt;
+ (void) printInt:(int) a
              int:(int) b;

@end


@implementation Hello

+ (struct IntInt) intInt
{
   return( (struct IntInt){ .a = 17, .b = 47 });
}

+ (void) printInt:(int) a
              int:(int) b
{
   printf( "%s %d,%d\n", __FUNCTION__, a, b);
}


@end


int  main( int argc, char *argv[])
{
   MulleJS  *js;
   BOOL     success;

   js      = [MulleJS object];
   success = [js runScriptUTF8String:""
    "objc( 'Hello', 'printInt:', 18, 'int:', 48); \n"
    "objc( 'Hello', 'printInt:', 18, 'int:', 49); \n"
    "var ii = objc( 'Hello', 'intInt'); \n"
    "objc( 'Hello', 'printInt:', ii[ 0], 'int:', ii[ 1]); \n"
   ];

   return( success ? 0 : -1);
}
