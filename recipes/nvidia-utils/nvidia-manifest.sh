# shellcheck shell=bash disable=SC2154
# (A copy of this file is in nvidia-580xx-utils/: each recipe folder is built on its own. Keep them the same.)
# Installs the user-space half of an extracted NVIDIA-Linux-*.run into
# $pkgdir the way nvidia-installer would: by reading its .manifest (each
# line: file, mode, type, [subtype/arguments...], MODULE:name). Modelled on
# Gentoo's nvidia-drivers ebuild. Left out: what libglvnd provides (libGL,
# libEGL, ...), the kernel module sources, 32-bit libraries, the installer,
# nvidia-settings/-xconfig (GTK tools, built from source if ever), docs.
nv_install_manifest() { # $1: the extracted .run folder
    local d=$1 m mod f into t mode
    local -A paths=(
        [APPLICATION_PROFILE]=/usr/share/nvidia
        [CUDA_ICD]=/etc/OpenCL/vendors
        [EGL_EXTERNAL_PLATFORM_JSON]=/usr/share/egl/egl_external_platform.d
        [FIRMWARE]=/usr/lib/firmware/nvidia/$pkgver
        [GBM_BACKEND_LIB_SYMLINK]=/usr/lib/gbm
        [GLVND_EGL_ICD_JSON]=/usr/share/glvnd/egl_vendor.d
        [OPENGL_DATA]=/usr/share/nvidia
        [VULKANSC_ICD_JSON]=/usr/share/vulkansc
        [VULKAN_ICD_JSON]=/usr/share/vulkan
        [WINE_LIB]=/usr/lib/nvidia/wine
        [XORG_OUTPUTCLASS_CONFIG]=/usr/share/X11/xorg.conf.d
        [GLX_MODULE_SHARED_LIB]=/usr/lib/xorg/modules/extensions
        [GLX_MODULE_SYMLINK]=/usr/lib/xorg/modules
        [XMODULE_SHARED_LIB]=/usr/lib/xorg/modules
    )
    (
    cd "$d" || exit 1
    while IFS=' ' read -ra m; do
        [ ${#m[@]} -ge 3 ] && [[ ${m[-1]} == MODULE:* ]] || continue
        mod=${m[-1]#MODULE:}
        case $mod in installer|nvpd) continue ;; esac
        f=${m[0]##*/}
        case $f in
            libGLX_indirect*|libnvidia-gtk*|libnvidia-wayland-client*|nvidia-settings*|nvidia-xconfig*|libnvidia-pkcs11.so*) continue ;;
        esac
        case ${m[2]} in
            FIRMWARE_SYMLINK|GLVND_LIB|GLVND_SYMLINK|EGL_CLIENT*|GLX_CLIENT*|OPENCL_WRAPPER*) continue ;;
            DOCUMENTATION|DOT_DESKTOP|*_SRC|DKMS_CONF|SYSTEMD_UNIT*|SYSTEMD_SLEEP_SCRIPT|INSTALLER_BINARY) continue ;;
            MANPAGE)
                install -d "$pkgdir/usr/share/man/man1"
                gzip -dc "${m[0]}" > "$pkgdir/usr/share/man/man1/${f%.gz}"
                continue ;;
            GBM_BACKEND_LIB_SYMLINK) m[4]=../${m[4]} ;;
            VDPAU_SYMLINK) m[4]=vdpau/; m[5]=${m[5]#vdpau/} ;;
        esac
        if [ -n "${paths[${m[2]}]:-}" ]; then into=${paths[${m[2]}]}
        elif [ "${m[2]}" = EXPLICIT_PATH ]; then into=${m[3]}
        elif [[ ${m[2]} == *_BINARY ]]; then into=/usr/bin
        elif [ "${m[3]:-}" = COMPAT32 ]; then continue
        elif [[ ${m[2]} == *_LIB || ${m[2]} == *_SYMLINK ]]; then into=/usr/lib
        else echo "nvidia: no place for ${m[0]} (${m[2]})"; exit 1
        fi
        [[ ${m[3]:-} == ?*/ ]] && into+=/${m[3]%/}
        [[ ${m[4]:-} == ?*/ ]] && into+=/${m[4]%/}
        install -d "$pkgdir$into"
        if [[ ${m[2]} == *_SYMLINK ]]; then
            t=${m[4]}; [[ $t == */ ]] && t=${m[5]}
            ln -sfn "$t" "$pkgdir$into/$f"
            continue
        fi
        mode=$(printf %o $(( 8#${m[1]} | 8#200 )))      # 444 -> 644
        install -m "$mode" "${m[0]}" "$pkgdir$into/$f"
        # sonames the manifest has no link for
        if [[ $f =~ ^(libnvidia-(ngx|tileiras)\.so)\. ]]; then
            ln -sfn "$f" "$pkgdir$into/${BASH_REMATCH[1]}.1"
        fi
    done < .manifest
    )
}

# The kernel the build root has headers for (linux-headers)
nv_kver() {
    local b
    for b in /usr/lib/modules/*/build/Makefile; do
        [ -f "$b" ] && { b=${b%/build/Makefile}; echo "${b##*/}"; return; }
    done
    echo "no kernel headers in /usr/lib/modules/*/build (linux-headers)" >&2
    return 1
}
