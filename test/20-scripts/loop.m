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

+ (Rect) plus1Rect:(Rect) a;

@end


@implementation Hello

+ (Rect) plus1Rect:(Rect) a
{
   a.x += 1;
   a.y += 1;
   a.w += 1;
   a.h += 1;
   return( a);
}

@end



/*
   void test_loop(void)
   rect.x = 1000000

   real   0m2.642s
   user   0m2.608s
   sys   0m0.027s
*/
void  test_loop( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var i = 0; \n"
    "var rect = [ 0, 1848.0, 1848, -1 ]; \n"
    "for( i = 0; i < 1000000; i++) \n"
    "{ \n"
    "   var cls=objc_getClass('Hello'); \n"
    "   var sel=objc_registerSelector('plus1Rect:'); \n"
    "   rect = objc_call( cls, sel, rect); \n"
    "}\n"
    "print( 'rect.x = ' + rect[ 0].toString()); \n"
   ];
}



int  main( int argc, char *argv[])
{
   test_loop();
   return( 0);
}
