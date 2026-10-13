#import <MulleJS/MulleJS.h>

#include <stdio.h>



@interface Hello : NSObject

+ (NSDictionary *) gimmeADictionary;

@end


@implementation Hello

+ (NSDictionary *) gimmeADictionary
{
   return( @{ 
              @"prefix": @"VfL", 
              @"name":   @"Bochum",
              @"year":   @(1848)
            }
         );
}

@end



int  main( int argc, char *argv[])
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var cls=objc_get_class('Hello'); \n"
    "var sel=objc_register_selector('gimmeADictionary'); \n"
    "var dict=objc_call( cls, sel); \n"
    "print( 'value: ' + dict.toString()); \n"
   ];

   return( 0);
}
