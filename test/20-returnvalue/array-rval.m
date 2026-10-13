#import <MulleJS/MulleJS.h>

#include <stdio.h>



@interface Hello : NSObject

+ (NSArray *) gimmeAnArray;

@end


@implementation Hello

+ (NSArray *) gimmeAnArray
{
   return( @[ @"VfL", @"Bochum", @"1848"]);
}

@end



int  main( int argc, char *argv[])
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var cls=objc_get_class('Hello'); \n"
    "var sel=objc_register_selector('gimmeAnArray'); \n"
    "var arr=objc_call( cls, sel); \n"
    "print( 'value: ' + arr.toString()); \n"
   ];

   return( 0);
}
