//
//  AnnotationBackgroundPreviewViews.swift
//  Screendrop
//

import AppKit
import CoreGraphics
import SwiftUI

struct AnnotationCustomWallpaperPreview: View {
    let wallpaper: AnnotationCustomWallpaper
    var maxPixelSize: CGFloat = 900

    @State private var image: CGImage?
    @State private var isLoading = true
    @State private var didFail = false
    @State private var cacheLease: BoundedCGImageCache.Lease?
    @State private var loadGeneration = UUID()

    var body: some View {
        GeometryReader { proxy in
            if let image {
                Image(decorative: image, scale: 1, orientation: .up)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else if didFail {
                Color.black
                    .overlay {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    }
            } else {
                Color(nsColor: .controlBackgroundColor)
                    .overlay {
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
            }
        }
        .onAppear { cacheLease = AnnotationWallpaperPreviewCache.beginUse() }
        .onDisappear {
            loadGeneration = UUID()
            image = nil
            cacheLease = nil
        }
        .task(id: cacheID) {
            await loadImage()
        }
    }

    private var cacheID: String {
        AnnotationWallpaperPreviewCache.cacheID(for: wallpaper.url, maxPixelSize: maxPixelSize)
    }

    @MainActor
    private func loadImage() async {
        guard !Task.isCancelled else { return }
        let generation = UUID()
        loadGeneration = generation
        if cacheLease == nil { cacheLease = AnnotationWallpaperPreviewCache.beginUse() }
        image = nil
        isLoading = true
        didFail = false

        let loadedImage = await AnnotationWallpaperPreviewCache.shared.image(
            for: wallpaper.url,
            maxPixelSize: maxPixelSize
        )

        guard !Task.isCancelled, loadGeneration == generation, cacheLease != nil else { return }
        image = loadedImage
        didFail = loadedImage == nil
        isLoading = false
    }
}
