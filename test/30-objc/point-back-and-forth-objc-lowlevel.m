#import <MulleJS/MulleJS.h>

#include <stdio.h>


typedef struct
{
   float   x;
   float   y;
} Point;


@interface Hello : NSObject

+ (Point) point;
+ (void) printPoint:(Point) value;

@end


@implementation Hello

+ (Point) point
{
   return( (Point){ .x = 18, .y = 48 });
}

+ (void) printPoint:(Point) value
{
   printf( "%s %.f,%.f\n", __PRETTY_FUNCTION__, value.x, value.y);
}

+ (void) printPoint:(Point) value
              point:(Point) value2
{
   printf( "%s %.f,%.f\n", __PRETTY_FUNCTION__, value.x, value.y);
   printf( "%s %.f,%.f\n", __PRETTY_FUNCTION__, value2.x, value2.y);
}

@end



int  main( int argc, char *argv[])
{
   MulleJS  *js;
   BOOL     success;

   js      = [MulleJS object];
   success = [js runScriptUTF8String:""
                   "var arr = [Hello point]; \n"
                   // "debugger; \n"
                   "objc( 'Hello', 'printPoint:', arr); \n"
                   // "debugger; \n"
                   "objc( 'Hello', 'printPoint:', arr, 'point:', arr); \n"
                   // "debugger; \n"
                  ];

   return( success ? 0 : -1);
}
