# R8 rules for the release build.
#
# NewPipeExtractor (PlayCut's download engine, see build.gradle.kts)
# pulls in Mozilla Rhino as a transitive dependency. Rhino's
# desktop-only code paths reference java.beans classes, which do not
# exist on Android; those paths never run on-device, but R8 aborts
# the release build when it cannot resolve the classes. R8's own
# generated missing_rules.txt prescribes exactly this suppression.
-dontwarn java.beans.**
