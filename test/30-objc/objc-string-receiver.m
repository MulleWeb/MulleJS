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
      "   var s = [NSString stringWithString:'x'];\n"
      "   return( objc( s, 'length'));\n"
      "}\n"
      "print( f());\n"
   ];

   return( success ? 0 : -1);
}
