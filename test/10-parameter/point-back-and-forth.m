#import <MulleJS/MulleJS.h>

#include <stdio.h>


typedef struct
{
   float   x;
   float   y;
} Point;


@interface Hello : NSObject

+ (Point) point;
+ (void) printPoint:(Point) rect;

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
    "var cls=objc_get_class('Hello'); \n"
    "var sel2=objc_register_selector('point'); \n"
    "debugger; \n"
    "var arr=objc_call( cls, sel2); \n"
    "debugger; \n"
    "var sel=objc_register_selector('printPoint:'); \n"
    "objc_call( cls, sel, arr); \n"
    "debugger; \n"
    "objc_call( cls, sel, arr); \n"
    "debugger; \n"
    "objc_call( cls, sel, arr); \n"
    "debugger; \n"
   ];

}

int  main( int argc, char *argv[])
{
   test_rect();
   return( 0);
}
