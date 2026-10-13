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

+ (void) printRect:(Rect) rect;

@end


@implementation Hello

+ (void) printRect:(Rect) value
{
   printf( "%s %.f,%.f,%d,%d\n", __PRETTY_FUNCTION__, value.x, value.y, value.w, value.h);
}

@end



void  test_rect( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var i = 0; \n"
    "for( i = 0; i < 10000; i++) \n"
    "{ \n"
    "var cls=objc_get_class('Hello'); \n"
    "var sel=objc_register_selector('printRect:'); \n"
    "objc_call( cls, sel, [ 18.0, 48.0, 1848, -1 ]); \n"
    "}\n"
    ];

}

int  main( int argc, char *argv[])
{
   test_rect();
   return( 0);
}
