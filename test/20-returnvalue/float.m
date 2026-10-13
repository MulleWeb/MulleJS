#import <MulleJS/MulleJS.h>

#include <stdio.h>
#include <math.h>


#ifdef _WIN32
static inline int  is_negative_infinity( double x)
{
    return( isinf( x) && signbit( x));
}
#else
static inline int  is_negative_infinity( double x)
{
    return( isinf( x) < 0);
}
#endif

void  test_float( float value)
{
   MulleJS  *js;
   char     *script;

   fprintf( stderr, "%s %g\n", __PRETTY_FUNCTION__, value);

   if( isinf( value))
   {
      script = MulleObjC_asprintf( 
       "var cls=objc_get_class('NSNumber'); \n"
       "var sel=objc_register_selector('numberWithFloat:'); \n"
       "var obj=objc_call( cls, sel, %sInfinity); \n"
       "var sel2=objc_register_selector('floatValue'); \n"
       "var value=objc_call( obj, sel2); \n"
       "print( 'value: ' + value.toString()); \n", is_negative_infinity( value)
                                                   ? "-"
                                                   : "");
   }
   else
   {
      script = MulleObjC_asprintf( 
       "var cls=objc_get_class('NSNumber'); \n"
       "var sel=objc_register_selector('numberWithFloat:'); \n"
       "var obj=objc_call( cls, sel, %g); \n"
       "var sel2=objc_register_selector('floatValue'); \n"
       "var value=objc_call( obj, sel2); \n"
       "print( 'value: ' + value.toString()); \n", value);
   }

   js = [MulleJS object];
   if( ! [js runScriptUTF8String:script])
      fprintf( stderr, "failure in script: %s", script);
}


static float   values[] = 
{
   -18.48e48,
   -1848,
   -18.48,
   -1,
   0,
   1,
   18.48,
   1848,
   18.48e48
};


int  main( int argc, char *argv[])
{
   unsigned int   i;

   for( i = 0; i < sizeof( values) / sizeof( values[ 0]); i++)
      test_float( values[ i]);
   return( 0);
}
