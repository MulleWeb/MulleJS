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

@end

void  test_rect( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var arr = [18, 48]; \n"
    //"debugger; \n"
    "[Hello printPoint:arr]; \n"
    //"debugger; \n"
    "[Hello printPoint:arr]; \n"
    //"debugger; \n"
   ];

}

int  main( int argc, char *argv[])
{
   test_rect();
   return( 0);
}
