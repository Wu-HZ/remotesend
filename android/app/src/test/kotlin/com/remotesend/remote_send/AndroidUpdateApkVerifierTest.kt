package com.remotesend.remote_send

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidUpdateApkVerifierTest {
    private fun matches(
        installedPackageName: String = "com.remotesend.remote_send",
        installedVersionCode: Long = 10,
        installedSigners: Set<String> = setOf("trusted-cert"),
        candidatePackageName: String = "com.remotesend.remote_send",
        candidateVersionName: String? = "1.2.0",
        candidateVersionCode: Long = 11,
        candidateSigners: Set<String> = setOf("trusted-cert"),
        expectedVersionName: String = "1.2.0",
        expectedVersionCode: Long = 11,
    ) = AndroidUpdateApkVerifier.identityMatches(
        installedPackageName, installedVersionCode, installedSigners,
        candidatePackageName, candidateVersionName, candidateVersionCode,
        candidateSigners, expectedVersionName, expectedVersionCode,
    )

    @Test fun matchingPackageVersionAndSignerMayInstall() {
        assertTrue(matches())
    }

    @Test fun mismatchedPackageOrCertCannotInstall() {
        assertFalse(matches(candidatePackageName = "com.attacker.app"))
        assertFalse(matches(candidateSigners = setOf("other-cert")))
        assertFalse(matches(candidateSigners = emptySet()))
        assertFalse(matches(installedSigners = emptySet()))
    }

    @Test fun downgradeAndTamperedVersionCannotInstall() {
        assertFalse(matches(candidateVersionCode = 10))
        assertFalse(matches(installedVersionCode = 11))
        assertFalse(matches(expectedVersionCode = 12))
        assertFalse(matches(candidateVersionName = "1.2.1"))
    }
}
