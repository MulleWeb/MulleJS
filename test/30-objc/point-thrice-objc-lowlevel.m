#import <MulleJS/MulleJS.h>

#include <stdio.h>


typedef struct
{
   float   x;
   float   y;
} Point;


@interface Hello : NSObject

+ (void) printPoint:(Point) rect;

@end


@implementation Hello

+ (void) printPoint:(Point) value
{
   printf( "%s %.f,%.f\n", __PRETTY_FUNCTION__, value.x, value.y);
}

@end

int  main( int argc, char *argv[])
{
   MulleJS  *js;
   BOOL     success;

   js      = [MulleJS object];
   success = [js runScriptUTF8String:""
    "var arr=[ 18.0, 48.0 ]; \n"
    //"debugger; \n"
    "objc( 'Hello', 'printPoint:', arr); \n"
    //"debugger; \n"
    "objc( 'Hello', 'printPoint:', arr); \n"
    //"debugger; \n"
    "objc( 'Hello', 'printPoint:', arr); \n"
    //"debugger; \n"
   ];

   return( success ? 0 : -1);
}
