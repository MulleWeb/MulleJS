#import <MulleJS/MulleJS.h>

#include <stdio.h>


void  test_double( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var cls=objc_get_class('NSNumber'); \n"
    "var sel=objc_register_selector('numberWithDouble:'); \n"
    "var obj=objc_call( cls, sel, -18.48e184); \n"
    "var sel2=objc_register_selector('doubleValue'); \n"
    "var value=objc_call( obj, sel2); \n"
    "print( 'value: ' + value.toString()); \n"
   ];
}


int  main( int argc, char *argv[])
{
   test_double();
   return( 0);
}
