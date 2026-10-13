#import <MulleJS/MulleJS.h>

#include <stdio.h>



@interface Hello : NSObject

+ (void) printArray:(NSArray *) value;

@end


@implementation Hello

+ (void) printArray:(NSArray *) value
{
   printf( "%s %s\n", __PRETTY_FUNCTION__, [value UTF8String]);
}

@end


void  test_array( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var cls=objc_get_class('Hello'); \n"
    "var sel=objc_register_selector('printArray:'); \n"
    "objc_call( cls, sel, [ 18.0, 48.0, 'VfL Bochum', true ]); \n"
   ];
}


int  main( int argc, char *argv[])
{
   test_array();
   return( 0);
}
