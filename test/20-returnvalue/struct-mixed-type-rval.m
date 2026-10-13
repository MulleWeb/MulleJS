#import <MulleJS/MulleJS.h>

#include <stdio.h>


struct Rect
{
   double   x;
   int      y;
   char     *w;
   NSString *h;
};

static inline struct Rect  RectMake( double x, int y, char *w, NSString *h)
{
   return( (struct Rect) { .x = x, .y = y, .w = w, .h = h });
}


@interface Hello : NSObject

+ (struct Rect) gimmeARect;

@end


@implementation Hello

+ (struct Rect) gimmeARect
{
   return( RectMake( 1, 8, "4", @"8"));
}

@end



int  main( int argc, char *argv[])
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var cls=objc_get_class('Hello'); \n"
    "var sel=objc_register_selector('gimmeARect'); \n"
    "var arr=objc_call( cls, sel); \n"
    "print( 'value: ' + arr.toString()); \n"
   ];

   return( 0);
}
