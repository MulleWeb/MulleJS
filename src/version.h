#ifndef mujs_objc_simp_version_h__
#define mujs_objc_simp_version_h__

/*
 *  version:  major, minor, patch
 */
#define MUJS_OBJC_SIMP_VERSION  ((0 << 20) | (7 << 8) | 56)


static inline unsigned int   mujs_objc_simp_get_version_major( void)
{
   return( MUJS_OBJC_SIMP_VERSION >> 20);
}


static inline unsigned int   mujs_objc_simp_get_version_minor( void)
{
   return( (MUJS_OBJC_SIMP_VERSION >> 8) & 0xFFF);
}


static inline unsigned int   mujs_objc_simp_get_version_patch( void)
{
   return( MUJS_OBJC_SIMP_VERSION & 0xFF);
}

#endif
