//
// TEST: a message sent to nil answers nil
//
// A nil receiver is not a third kind of "nothing": it is nil, the same value
// nil has as an argument or a return. So a send to nil comes back as nil, and
// `... === nil` holds.
//
// Both spellings of a send are checked, because they reach the bridge by
// different routes and each had its own way of getting this wrong:
//
//   [nil sel]  the sugar, which desugars to `nil.__mulle_objc_send( ...)`.
//              The engine's objc_get_field2 lets a nil receiver through -- the
//              send function is looked up on the global object and the nil is
//              passed as `this` -- instead of throwing on a property read of
//              null, as a plain get_field2 would.
//
//   objc(...)  goes through mulle_js_objc_dispatch(), which answers nil for a
//              receiver that became nil.
//
#import <MulleJS/MulleJS.h>

#include <stdio.h>


int   main( int argc, char *argv[])
{
   MulleJS  *js;

   js = [MulleJS object];

   [js runScriptUTF8String:""
      "var r;\n"
      "r = 'no';\n"
      "try { r = [nil description] === nil; }\n"
      "catch( e) { r = 'threw'; }\n"
      "print( 'sugar: ' + r);\n"
      "print( 'objc:  ' + (objc( nil, 'description') === nil));\n"
      "print( 'value: ' + objc( nil, 'description'));\n"];

   return( 0);
}
