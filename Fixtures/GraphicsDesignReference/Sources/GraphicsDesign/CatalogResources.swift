// SPDX-License-Identifier: Apache-2.0
import Foundation

/// One authoritative set of source JSON resources, two delivery carriers.
enum CatalogResources {
    static func data(_ name:String) throws -> Data {
        #if os(WASI)
        return try WASIEmbeddedResources.data(name)
        #else
        guard let url=Bundle.module.url(forResource:name,withExtension:"json",subdirectory:"Resources") else {
            throw DesignError.missingResource(name)
        }
        return try Data(contentsOf:url)
        #endif
    }
}
