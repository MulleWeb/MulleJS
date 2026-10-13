#import <MulleJS/MulleJS.h>

#include <stdio.h>


typedef struct
{
   float   x;
   float   y;
   int     w;
   int     h;
} Rect;


@interface Hello : NSObject

+ (Rect) rect;

@end


@implementation Hello

+ (Rect) rect
{
   Rect   value;

   value.x = 18;
   value.y = 48;
   value.w = 1848;
   value.h = -1848;

   return( value);
}

@end


void  test_rect_reverse( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var cls=objc_get_class('Hello'); \n"
    "var sel=objc_register_selector('rect'); \n"
    "var rect=objc_call( cls, sel, null); \n"
    "print( 'Rect:' + rect.toString()); \n"
   ];
}


int  main( int argc, char *argv[])
{
   test_rect_reverse();
   return( 0);
}
