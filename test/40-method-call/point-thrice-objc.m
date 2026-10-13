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

void  test_rect( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   // memo we do cls and sel just to keep the opcode trace more even
   [js runScriptUTF8String:""
    "var cls=objc_get_class('Hello'); \n"
    "var sel=objc_register_selector('printPoint:'); \n"
    "var arr=[ 18.0, 48.0 ]; \n"
//    "debugger; \n"
    "[Hello printPoint:arr]; \n"
//    "debugger; \n"
    "[Hello printPoint:arr]; \n"
//    "debugger; \n"
    "[Hello printPoint:arr]; \n"
//    "debugger; \n"
   ];

}

int  main( int argc, char *argv[])
{
   test_rect();
   return( 0);
}
