#import <MulleJS/MulleJS.h>

#include <stdio.h>


int  main( int argc, char *argv[])
{
   MulleJS  *js;
   BOOL     success;

   js      = [MulleJS object];
   success = [js runScriptUTF8String:""
      "function f()\n"
      "{\n"
      "   var r;\n"
      "\n"
      "   r = '';\n"
      "   try { objc_get_class( 'NoSuchClass'); r += 'A'; } catch( e) { r += 'B'; }\n"
      "   try { objc( 'NoSuchClass', 'foo'); r += 'C'; } catch( e) { r += 'D'; }\n"
      "   return( r);\n"
      "}\n"
      "print( f());\n"
   ];

   return( success ? 0 : -1);
}
