#Requires -Version 7.4
<#
.SYNOPSIS
    Compiles a Windows Terminal pixel shader the way Terminal does, and
    reports compiler errors.

.DESCRIPTION
    Uses d3dcompiler_47.dll, which ships with Windows. Compiles for ps_4_0
    (the lowest target Terminal supports), so a shader that passes here
    compiles on any GPU Terminal runs on. #include resolves relative to the
    shader's own folder, as it does in Terminal.

    Returns an object with Success and Messages; throws with -Strict.

.EXAMPLE
    ./tools/Test-Shader.ps1 terminal/glow.hlsl
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$Target = 'ps_4_0',
    [switch]$Strict
)

if (-not ('DevTerminal.ShaderCompiler' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace DevTerminal {
    [ComImport, Guid("8BA5FB08-5195-40e2-AC58-0D989C3A0102"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface ID3DBlob {
        [PreserveSig] IntPtr GetBufferPointer();
        [PreserveSig] UIntPtr GetBufferSize();
    }

    public static class ShaderCompiler {
        [DllImport("d3dcompiler_47.dll", CallingConvention = CallingConvention.Winapi)]
        private static extern int D3DCompile(
            [MarshalAs(UnmanagedType.LPStr)] string srcData, UIntPtr srcDataSize,
            [MarshalAs(UnmanagedType.LPStr)] string sourceName,
            IntPtr defines, IntPtr include,
            [MarshalAs(UnmanagedType.LPStr)] string entryPoint,
            [MarshalAs(UnmanagedType.LPStr)] string target,
            uint flags1, uint flags2,
            out ID3DBlob code, out ID3DBlob errors);

        // Returns the HRESULT; messages receives warnings and errors.
        public static int Compile(string source, string name, string entry, string target, out string messages) {
            ID3DBlob code, errors;
            // D3DCOMPILE_ENABLE_STRICTNESS (1 << 11), D3DCOMPILE_OPTIMIZATION_LEVEL3 (1 << 15).
            // (IntPtr)1 is D3D_COMPILE_STANDARD_FILE_INCLUDE: includes are found next to `name`.
            int hr = D3DCompile(source, (UIntPtr)source.Length, name, IntPtr.Zero, (IntPtr)1,
                                entry, target, (1u << 11) | (1u << 15), 0, out code, out errors);
            messages = errors == null ? "" :
                Marshal.PtrToStringAnsi(errors.GetBufferPointer(), (int)errors.GetBufferSize()).TrimEnd('\0', '\n', '\r');
            if (code != null) Marshal.ReleaseComObject(code);
            if (errors != null) Marshal.ReleaseComObject(errors);
            return hr;
        }
    }
}
'@
}

$full = (Resolve-Path $Path).Path
$source = Get-Content -LiteralPath $full -Raw
$messages = ''
$hr = [DevTerminal.ShaderCompiler]::Compile($source, $full, 'main', $Target, [ref]$messages)

$result = [pscustomobject]@{
    Path     = $full
    Target   = $Target
    Success  = $hr -ge 0
    HResult  = '0x{0:X8}' -f $hr
    Messages = $messages
}

if ($Strict -and -not $result.Success) {
    throw "Shader failed to compile ($($result.HResult)):`n$messages"
}
$result
